local ADDON, ns = ...

-- SAO Frames: action bars (opt-in module, db.saoBars.enabled; read once at login).
--
-- Five bars of our OWN buttons, "SAOFramesBar<b>Button<i>", made out of combat from Blizzard's
-- action button templates (ActionBarButtonTemplate for bar 1, MultiBar<n>ButtonTemplate for
-- the others - the same templates Blizzard's bars use, which only add the `buttonType` key
-- for the hotkey text). Each bar's buttons are children of a secure header
-- "SAOFrames_Bar<b>" (SecureHandlerStateTemplate). The template does everything a Blizzard
-- button does: its secure OnClick casts (and honours the ActionButtonUseKeyDown CVar), its
-- OnDragStart/OnReceiveDrag pick up / place actions (honouring "Lock Action Bars" and the
-- pick-up modifier), and its OnLoad registers the button with Blizzard's action event frames,
-- so icon, cooldown, usable/mana tint, range, count, charges and hotkey all update on their
-- own. We never call a Blizzard method on a Blizzard frame.
--
-- Slots: a button with ID i > 0 acts on slot i + (actionpage - 1) * 12, where actionpage is
-- the button's own "actionpage" attribute (falling back to its parent's). Bars 2-5 use the
-- pages of Blizzard's bars (6, 3, 4, 5 -> slots 61-72, 25-36, 37-48, 49-60). Bar 1's header
-- has a secure state driver ("page") that picks the page for vehicle / override / possess /
-- temporary shapeshift bars, the manual action bar pages and the bonus bars (forms, stealth,
-- skyriding) in the same order Blizzard's main bar does; its restricted snippet sets every
-- child's "actionpage" attribute (the template's OnAttributeChanged then re-reads the slot).
--
-- Empty slots: each header's restricted snippet shows a button only when its slot has an
-- action, or when the grid is on (bars unlocked, db.saoBars.showGrid, something picked up on
-- the cursor). It runs on page changes (so form swaps in combat are right), on a [cursor]
-- state driver, and from Lua (header:Execute) out of combat after slot / setting changes.
--
-- Blizzard's MainActionBar, MultiBarBottomLeft/Right, MultiBarLeft/Right and OverrideActionBar
-- are parked under a hidden frame of ours (SetParent only, out of combat) while the module is
-- on; a /reload with the module off gives them back untouched. Keys bound to ACTIONBUTTONn /
-- MULTIACTIONBAR<x>BUTTONn are pointed at our buttons with override bindings (keys of disabled
-- bars / hidden button slots at a do-nothing secure button, so they never reach the parked bars;
-- bar 1 can't be disabled and ACTIONBUTTON1-12 always go to its own 12 buttons - see SNIPPET_VIS).
-- Anything protected (headers, buttons, bindings, parking) only changes out of combat;
-- changes asked for in combat are queued for PLAYER_REGEN_ENABLED.

local ACCENT_R, ACCENT_G, ACCENT_B = 0.36, 0.78, 0.94
local WHITE = "Interface\\Buttons\\WHITE8X8"
local MAX_BUTTONS = 12
local NUM_BARS = 5

ns.BARS_FRAMES = { "SAOFrames_Bar1", "SAOFrames_Bar2", "SAOFrames_Bar3", "SAOFrames_Bar4", "SAOFrames_Bar5" }

-- per bar: the Blizzard page its slots come from, the binding prefix its keys use and the
-- Blizzard template that carries that prefix as `buttonType`
local BAR_PAGE   = { 1, 6, 3, 4, 5 }
local BAR_BIND   = { "ACTIONBUTTON", "MULTIACTIONBAR1BUTTON", "MULTIACTIONBAR3BUTTON", "MULTIACTIONBAR4BUTTON", "MULTIACTIONBAR2BUTTON" }
local BAR_TMPL   = { "ActionBarButtonTemplate", "MultiBar1ButtonTemplate", "MultiBar3ButtonTemplate",
                     "MultiBar4ButtonTemplate", "MultiBar2ButtonTemplate" }

local BAR_DEFAULTS = {
    { enabled = true, buttons = 12, cols = 12, layout = "grid", spacing = 6, size = 40, scale = 1,
      arcRadius = 150, arcSpan = 140, point = { "BOTTOM", "BOTTOM", 0, 80 } },
    { enabled = true, buttons = 12, cols = 12, layout = "grid", spacing = 6, size = 40, scale = 1,
      arcRadius = 150, arcSpan = 140, point = { "BOTTOM", "BOTTOM", 0, 142 } }, -- clears bar 1's drag handle
    { enabled = true, buttons = 12, cols = 1, layout = "grid", spacing = 6, size = 40, scale = 1,
      arcRadius = 150, arcSpan = 140, point = { "RIGHT", "RIGHT", -40, 0 } },
    { enabled = true, buttons = 12, cols = 3, layout = "grid", spacing = 6, size = 40, scale = 1,
      arcRadius = 150, arcSpan = 140, point = { "LEFT", "LEFT", 40, 0 } },
    { enabled = true, buttons = 7, cols = 12, layout = "arc", spacing = 6, size = 40, scale = 1,
      arcRadius = 150, arcSpan = 140, point = { "BOTTOM", "BOTTOM", 0, 300 } },
}
local LAYOUT_KEYS = { "buttons", "cols", "layout", "spacing", "size", "scale", "arcRadius", "arcSpan" }
local GLOBAL_DEFAULTS = { enabled = false, fadeOOC = false, fadeAlpha = 0.25, showGrid = false }
local CUE_DEFAULTS = { proc = true, range = true, mana = true, cdText = true }

-- Blizzard frames parked while the module is on, and frames that must stay visible (if one
-- of them turns out to live inside a bar, that bar is left alone rather than hiding it).
local BLIZZ_BARS = { "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarLeft", "MultiBarRight", "OverrideActionBar" }
local KEEP_SHOWN = { "MicroMenuContainer", "MicroMenu", "BagsBar", "MainMenuBarBackpackButton", "ExtraActionBarFrame",
                     "ExtraAbilityContainer", "ZoneAbilityFrame", "PetActionBar", "PossessActionBar", "StanceBar",
                     "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer", "StatusTrackingBarManager",
                     "QueueStatusButton", "SAOFrames_StanceBar" }

local function DB() return (ns.GetDB and ns.GetDB()) or nil end
local function InCombat() return InCombatLockdown and InCombatLockdown() end
local function LogErr(where, err)
    if ns.LogError then pcall(ns.LogError, "action bars (" .. where .. "): " .. tostring(err)) end
end
local function Print(msg) print("|cff7fd1ffSAO Frames|r: " .. msg) end

local function Font(fs, size)
    local path = ns.fontPath or STANDARD_TEXT_FONT
    if not pcall(fs.SetFont, fs, path, size, "OUTLINE") or not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local function CopyPoint(p) return { p[1], p[2], p[3], p[4] } end

-- db.saoBars with every missing key filled in (nil until the main addon's db exists)
local function Settings()
    local db = DB()
    if not db then return nil end
    local s = db.saoBars
    if type(s) ~= "table" then s = {}; db.saoBars = s end
    for k, v in pairs(GLOBAL_DEFAULTS) do if s[k] == nil then s[k] = v end end
    if type(s.cues) ~= "table" then s.cues = {} end
    for k, v in pairs(CUE_DEFAULTS) do if s.cues[k] == nil then s.cues[k] = v end end
    for b = 1, NUM_BARS do
        if type(s[b]) ~= "table" then s[b] = {} end
        for k, v in pairs(BAR_DEFAULTS[b]) do
            if s[b][k] == nil and k ~= "point" then s[b][k] = v end
        end
    end
    -- bar 1 carries the vehicle / override / possess / skyriding abilities: never disabled
    -- (an old save or a slash command could have turned it off)
    s[1].enabled = true
    return s
end

local function Clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function Int(v, lo, hi) v = tonumber(v); if not v then return nil end return Clamp(math.floor(v + 0.5), lo, hi) end
local function Num(v, lo, hi) v = tonumber(v); if not v then return nil end return Clamp(v, lo, hi) end
local function Bool(v) if type(v) == "boolean" then return v end return nil end

local BAR_VALID = {
    enabled = Bool,
    buttons = function(v) return Int(v, 1, MAX_BUTTONS) end,
    cols = function(v) return Int(v, 1, MAX_BUTTONS) end,
    layout = function(v) if v == "grid" or v == "arc" then return v end return nil end,
    spacing = function(v) return Int(v, 0, 40) end,
    size = function(v) return Int(v, 20, 80) end,
    scale = function(v) v = Num(v, 0.5, 2); return v and math.floor(v * 100 + 0.5) / 100 end,
    arcRadius = function(v) return Int(v, 40, 500) end,
    arcSpan = function(v) return Int(v, 10, 360) end,
    point = function(v)
        if type(v) == "table" and type(v[1]) == "string" and type(v[2]) == "string"
            and tonumber(v[3]) and tonumber(v[4]) then
            return { v[1], v[2], tonumber(v[3]), tonumber(v[4]) }
        end
        return nil
    end,
}
local GLOBAL_VALID = {
    enabled = Bool, fadeOOC = Bool, showGrid = Bool,
    fadeAlpha = function(v) return Num(v, 0, 1) end,
}

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

local active          -- module running this session (enabled at login and not blocked)
local initDone
local unlocked = false
local dragging = false -- ACTIONBAR_SHOWGRID seen out of combat (cursor holds an action)
local combat = false   -- between PLAYER_REGEN_DISABLED and _ENABLED (DISABLED fires before lockdown)
local bars = {}       -- [b] = { header, buttons = {}, mover, ... }
local allButtons = {}
local leaveBtn
local pending = { layout = {}, bindings = false, grid = false, indices = false, park = false, reset = false,
                  resetPos = false }
local bindSig = {}
local blizzHome = {}  -- parked Blizzard frame -> its old parent
local Layout, ApplyBindings, RefreshGrid, ApplyFade -- forward

local hider = CreateFrame("Frame")
hider:Hide()

---------------------------------------------------------------------------
-- Other action bar addons
---------------------------------------------------------------------------

local function Loaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, res = pcall(C_AddOns.IsAddOnLoaded, name)
        return ok and res and true or false
    end
    if IsAddOnLoaded then
        local ok, res = pcall(IsAddOnLoaded, name)
        return ok and res and true or false
    end
    return false
end

-- ElvUI only counts when its own action bars are on (or when we can't tell yet).
local function ElvBarsOn()
    local E = type(_G.ElvUI) == "table" and _G.ElvUI[1]
    local priv = type(E) == "table" and E.private
    if type(priv) == "table" and type(priv.actionbar) == "table" and priv.actionbar.enable == false then
        return false
    end
    return true
end

function ns.BarsBlockedBy()
    if Loaded("Bartender4") then return "Bartender4" end
    if Loaded("Dominos") then return "Dominos" end
    if Loaded("ElvUI") and ElvBarsOn() then return "ElvUI" end
    return nil
end

function ns.BarsIsEnabled()
    local s = Settings()
    return (s and s.enabled == true and not ns.BarsBlockedBy()) and true or false
end

---------------------------------------------------------------------------
-- Secure snippets (restricted environment; `self` is the bar's header)
---------------------------------------------------------------------------

-- Show a button when its slot has an action or the grid is on. Vehicle / override / possess /
-- temporary shapeshift bars ("special") always show their first six buttons, like Blizzard's
-- override bar, because their slots can fill in a moment after the swap (possibly in combat).
-- Buttons past the bar's count ("trimmed", i > sao-count) are hidden AND have their "type" /
-- "typerelease" attributes cleared, so a key bound to one (bar 1's ACTIONBUTTON keys always
-- point at bar 1's own 12 buttons) does nothing: the template's secure click reads "type".
-- On bar 1's special pages and the bonus bar 5 page (skyriding, "sao-full") all 12 buttons
-- count, so none of those abilities is lost to a trimmed bar; the extra ones sit in a row
-- beside the bar (LayoutBar) and get type "action" back.
local SNIPPET_VIS = [[
    local grid = (self:GetAttribute("sao-grid") or 0) > 0
    local grab = self:GetAttribute("state-grab")
    if grab == "1" or grab == 1 then grid = true end
    local n = self:GetAttribute("sao-count") or 12
    local page = self:GetAttribute("sao-page") or 1
    local special = self:GetAttribute("sao-special") == 1
    local lim = n
    if special or self:GetAttribute("sao-full") == 1 then lim = 12 end
    for i = 1, 12 do
        local btn = self:GetFrameRef("b" .. i)
        if btn then
            local show = false
            if i <= lim then
                if grid or (special and i <= 6) or not HasAction then
                    show = true
                elseif HasAction((page - 1) * 12 + i) then
                    show = true
                end
            end
            local t, tr = "", "" -- empty type: the button does nothing (always a valid attribute value)
            if i <= lim then t, tr = "action", "actionrelease" end
            if btn:GetAttribute("type") ~= t then btn:SetAttribute("type", t) end
            if btn:GetAttribute("typerelease") ~= tr then btn:SetAttribute("typerelease", tr) end
            if show then btn:Show() else btn:Hide() end
        end
    end
]]

-- Bar 1 paging. newstate is a page number or a name whose page the header keeps as an
-- attribute ("sao-page-<name>", set out of combat from the game's own bar indices).
local SNIPPET_PAGE = [[
    local p = tonumber(newstate)
    local special, full = 0, 0
    if p and p == self:GetAttribute("sao-page-bonus5") then full = 1 end
    if not p then
        if newstate == "prowl" then
            p = self:GetAttribute("sao-page-prowl") or 8
            local any = false
            if HasAction then
                for i = 1, 12 do
                    if HasAction((p - 1) * 12 + i) then any = true break end
                end
            end
            if not any then p = self:GetAttribute("sao-page-prowlbase") or 7 end
        else
            p = self:GetAttribute("sao-page-" .. newstate)
            special, full = 1, 1
        end
    end
    p = p or 1
    self:SetAttribute("sao-page", p)
    self:SetAttribute("sao-special", special)
    self:SetAttribute("sao-full", full)
    self:SetAttribute("actionpage", p)
    for i = 1, 12 do
        local btn = self:GetFrameRef("b" .. i)
        if btn then btn:SetAttribute("actionpage", p) end
    end
]] .. SNIPPET_VIS

local function NumPages() return (type(NUM_ACTIONBAR_PAGES) == "number" and NUM_ACTIONBAR_PAGES) or 6 end

local function BarIndex(cName, gName, fallback)
    local fn = C_ActionBar and C_ActionBar[cName] or _G[gName]
    if fn then
        local ok, v = pcall(fn)
        if ok and type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v > 0 then return v end
    end
    return fallback
end

-- The game's own page numbers for the special bars, stored on bar 1's header (out of combat).
local function ApplyIndices()
    local bar = bars[1]
    if not bar then return end
    if InCombat() then pending.indices = true return end
    pending.indices = false
    local h, base = bar.header, NumPages()
    -- fallbacks: the 12.x pages (ActionButtonUtil.ActionBarType: VehicleBar 16, TempShapeshiftBar
    -- 17, OverrideBar 18; pages 13-15 belong to MultiBar5-7 since Dragonflight)
    h:SetAttribute("sao-page-vehicle", BarIndex("GetVehicleBarIndex", "GetVehicleBarIndex", 16))
    h:SetAttribute("sao-page-override", BarIndex("GetOverrideBarIndex", "GetOverrideBarIndex", 18))
    h:SetAttribute("sao-page-tempshape", BarIndex("GetTempShapeshiftBarIndex", "GetTempShapeshiftBarIndex", 17))
    h:SetAttribute("sao-page-possess", base + 5) -- possess uses bonus bar 5
    h:SetAttribute("sao-page-prowl", base + 2)
    h:SetAttribute("sao-page-prowlbase", base + 1)
    h:SetAttribute("sao-page-bonus5", base + 5) -- [bonusbar:5] (skyriding): all 12 buttons count
end

-- Same precedence as Blizzard's main bar: vehicle > override > possess > temporary
-- shapeshift > manual page (2-6) > bonus bar (forms, stealth, skyriding) > page 1.
local function PageConditions()
    local base = NumPages()
    local parts = { "[vehicleui] vehicle", "[overridebar] override", "[possessbar] possess", "[shapeshift] tempshape" }
    for p = 2, base do parts[#parts + 1] = ("[actionbar:%d] %d"):format(p, p) end
    parts[#parts + 1] = ("[bonusbar:5] %d"):format(base + 5)
    local _, class = UnitClass("player")
    -- druid: cat form while prowling uses its own page when the player filled it
    if class == "DRUID" then parts[#parts + 1] = "[bonusbar:1,stealth] prowl" end
    for k = 1, 4 do parts[#parts + 1] = ("[bonusbar:%d] %d"):format(k, base + k) end
    parts[#parts + 1] = "1"
    return table.concat(parts, "; ")
end

---------------------------------------------------------------------------
-- Movers (visible while unlocked only)
---------------------------------------------------------------------------

local DASH, GAP = 4, 3

-- 1 px dashed outline around the mover, rebuilt when the bar's size changes.
local function Dashes(m, w, h)
    m.dashes = m.dashes or {}
    local used = 0
    local function Dash(x, y, dw, dh)
        used = used + 1
        local t = m.dashes[used]
        if not t then
            t = m:CreateTexture(nil, "BORDER")
            t:SetTexture(WHITE)
            t:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 0.85)
            m.dashes[used] = t
        end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", m, "TOPLEFT", x, -y)
        t:SetSize(dw, dh)
        t:Show()
    end
    for x = 0, w - 1, DASH + GAP do
        local dw = math.min(DASH, w - x)
        Dash(x, 0, dw, 1)
        Dash(x, h - 1, dw, 1)
    end
    for y = 0, h - 1, DASH + GAP do
        local dh = math.min(DASH, h - y)
        Dash(0, y, 1, dh)
        Dash(w - 1, y, 1, dh)
    end
    for i = used + 1, #m.dashes do m.dashes[i]:Hide() end
end

local function SavePos(b)
    local s, bar = Settings(), bars[b]
    if not (s and bar) then return end
    local p, _, rp, x, y = bar.header:GetPoint(1)
    if p then s[b].point = { p, rp, x, y } end
end

local function ApplyPos(b)
    local s, bar = Settings(), bars[b]
    if not (s and bar) or InCombat() then return end
    local h = bar.header
    local p = s[b].point
    if type(p) ~= "table" or not p[1] then p = BAR_DEFAULTS[b].point end
    h:ClearAllPoints()
    h:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

local PlaceHandle -- forward (mover section below)
local PlaceAround -- forward: bar 1's extra buttons and leave-vehicle button (LayoutBar section)

local function StopDrag(b)
    local bar = bars[b]
    local m = bar and bar.mover
    if not (m and m.moving) then return end
    m.moving = nil
    pcall(bar.header.StopMovingOrSizing, bar.header)
    pcall(bar.header.SetUserPlaced, bar.header, false) -- our db keeps the position
    local db = DB()
    if db and db.snap and ns.SnapToGrid and not InCombat() then pcall(ns.SnapToGrid, bar.header) end
    SavePos(b)
    if PlaceHandle then pcall(PlaceHandle, b) end
    if PlaceAround then pcall(PlaceAround, b) end
end

-- The mover is two parts: a frame over the buttons that only draws (1 px dashed outline and a
-- faint fill; never mouse-enabled, so the buttons under it stay clickable and take drops and
-- drags while unlocked), and an 18 px drag handle strip above the buttons (below them when
-- the bar sits at the top of the screen) that is mouse-enabled only while unlocked. The
-- handle is kept at screen scale (1 / the bar's scale) so it stays readable on small bars.
local HANDLE_H = 18

local function CreateMover(b)
    local bar = bars[b]
    local h = bar.header
    local m = CreateFrame("Frame", nil, h)
    m:SetAllPoints(h)
    m:SetFrameLevel(h:GetFrameLevel() + 30)
    m:EnableMouse(false)
    local fill = m:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.08)

    local hd = CreateFrame("Frame", nil, m)
    hd:SetHeight(HANDLE_H)
    hd:SetFrameLevel(m:GetFrameLevel() + 2)
    local bg = hd:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.07, 0.09, 0.9)
    local edge = hd:CreateTexture(nil, "BORDER")
    edge:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.85)
    edge:SetHeight(1)
    hd.edge = edge
    local glow = hd:CreateTexture(nil, "ARTWORK")
    glow:SetAllPoints()
    glow:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.18)
    glow:Hide()
    hd.label = hd:CreateFontString(nil, "OVERLAY")
    Font(hd.label, 10)
    hd.label:SetPoint("LEFT", hd, "LEFT", 6, 0)
    hd.label:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    hd.label:SetText("BAR " .. b .. " \194\183 drag")
    hd:SetScript("OnEnter", function() glow:Show() end)
    hd:SetScript("OnLeave", function() glow:Hide() end)
    -- a click (not only a drag) picks the bar for arrow-key nudging
    hd:SetScript("OnMouseDown", function() if ns.SelectFrame then pcall(ns.SelectFrame, h) end end)
    hd:RegisterForDrag("LeftButton")
    hd:SetScript("OnDragStart", function()
        local db = DB()
        if (db and db.locked) or InCombat() then return end
        if not pcall(h.StartMoving, h) then return end
        m.moving = true
        if ns.SnapPreview then pcall(ns.SnapPreview, h) end
    end)
    hd:SetScript("OnDragStop", function() StopDrag(b) end)
    hd:EnableMouse(false)
    m.handle = hd
    m:Hide()
    bar.mover = m
    -- arrow-key nudging (SAOFrames.lua's ns.NudgeFrame moves the header's UIParent point)
    h.saoNudgeSave = function() SavePos(b); pcall(PlaceHandle, b); pcall(PlaceAround, b) end
    -- SAOFrames.lua's click-away deselect treats clicks on these as inside the selection
    h.saoHitFrames = { hd }
end

-- Size the handle and put it above the bar, or below it when there is no room above.
PlaceHandle = function(b)
    local bar = bars[b]
    local m = bar and bar.mover
    local hd = m and m.handle
    if not hd then return end
    local h = bar.header
    local sc = h:GetScale()
    if not sc or sc <= 0 then sc = 1 end
    hd:SetScale(1 / sc)
    local w = (h:GetWidth() or 0) * sc
    local lw = (hd.label:GetStringWidth() or 0) + 12
    hd:SetWidth(math.max(w, lw, 40))
    local top, screenTop = h:GetTop(), UIParent:GetTop()
    local below = top and screenTop and (top * h:GetEffectiveScale() / UIParent:GetEffectiveScale()
        + (HANDLE_H + 2)) > screenTop
    hd:ClearAllPoints()
    hd.edge:ClearAllPoints()
    if below then
        hd:SetPoint("TOPLEFT", m, "BOTTOMLEFT", 0, -2) -- (offsets in the handle's own scale)
        hd.edge:SetPoint("TOPLEFT"); hd.edge:SetPoint("TOPRIGHT")
    else
        hd:SetPoint("BOTTOMLEFT", m, "TOPLEFT", 0, 2)
        hd.edge:SetPoint("BOTTOMLEFT"); hd.edge:SetPoint("BOTTOMRIGHT")
    end
end

local function ShowMover(b, shown)
    local bar = bars[b]
    local m = bar and bar.mover
    if not m then return end
    if not shown then StopDrag(b) end
    m:SetShown(shown)
    if m.handle then
        if shown then pcall(PlaceHandle, b) end
        m.handle:EnableMouse(shown)
    end
end

---------------------------------------------------------------------------
-- Buttons and bars
---------------------------------------------------------------------------

local function Enabled(b)
    if b == 1 then return true end -- bar 1 is never disabled
    local s = Settings()
    return s and s[b] and s[b].enabled ~= false
end

local function CreateButton(b, i)
    local bar = bars[b]
    local h = bar.header
    local name = "SAOFramesBar" .. b .. "Button" .. i
    local ok, btn = pcall(CreateFrame, "CheckButton", name, h, BAR_TMPL[b], i)
    if not ok or not btn then
        LogErr(BAR_TMPL[b], btn)
        btn = CreateFrame("CheckButton", name, h, "ActionBarButtonTemplate", i)
    end
    btn:SetID(i)
    -- plain writes on our own frame: the binding name shown as hotkey text and used by
    -- Quick Keybind mode (never `btn.bar` / `btn.index`: those make the template drive a bar)
    btn.buttonType = BAR_BIND[b]
    btn.commandName = BAR_BIND[b] .. i
    if btn.UpdateHotkeys then pcall(btn.UpdateHotkeys, btn, btn.buttonType) end
    btn:SetAttribute("actionpage", BAR_PAGE[b]) -- the template re-reads its slot
    btn:SetSize(40, 40)
    btn:Hide()
    h:SetFrameRef("b" .. i, btn)
    bar.buttons[i] = btn
    allButtons[#allButtons + 1] = btn
    if ns.BarsStyleButton then
        local okS, err = pcall(ns.BarsStyleButton, btn, b, i)
        if not okS then LogErr("style button", err) end
    end
    return btn
end

local function VisibilityConditions(b)
    if b == 1 then return "[petbattle] hide; show" end
    return "[petbattle][vehicleui][overridebar] hide; show"
end

local function CreateBar(b)
    local h = CreateFrame("Frame", "SAOFrames_Bar" .. b, UIParent, "SecureHandlerStateTemplate")
    h:SetFrameStrata("MEDIUM")
    h:SetClampedToScreen(true)
    h:SetMovable(true)
    h:EnableMouse(false)
    h:SetSize(40, 40)
    h:SetAttribute("actionpage", BAR_PAGE[b])
    h:SetAttribute("sao-page", BAR_PAGE[b])
    h:SetAttribute("sao-special", 0)
    h:SetAttribute("sao-count", MAX_BUTTONS)
    h:SetAttribute("sao-grid", 0)
    h:SetAttribute("_onstate-grab", SNIPPET_VIS)
    bars[b] = { header = h, buttons = {}, index = b }
    for i = 1, MAX_BUTTONS do CreateButton(b, i) end
    if b == 1 then
        ApplyIndices()
        h:SetAttribute("_onstate-page", SNIPPET_PAGE)
        local okD, err = pcall(RegisterStateDriver, h, "page", PageConditions())
        if not okD then LogErr("page driver", err) end
    end
    -- something on the cursor (spell / item / macro being dragged) shows empty slots, also in
    -- combat; out of combat the ACTIONBAR_SHOWGRID events do the same through "sao-grid"
    pcall(RegisterStateDriver, h, "grab", "[cursor] 1; 0")
    CreateMover(b)
    if ns.BarsStyleBar then
        local ok, err = pcall(ns.BarsStyleBar, h, b)
        if not ok then LogErr("style bar", err) end
    end
end

-- "Leave vehicle" button next to bar 1 (Blizzard's lives on the parked main bar). Like
-- Blizzard's MainMenuBarVehicleLeaveButton it is a plain Button whose OnClick asks for an
-- early landing on a taxi (TaxiRequestEarlyLanding) and calls VehicleExit otherwise; neither
-- is a protected function. Vehicle / taxi state changes in combat, so the visibility comes
-- from a secure state driver on our own SecureHandlerStateTemplate wrapper; the plain button
-- is its child and is shown / hidden with it (its own Show/Hide are never called).
local function OnTaxi()
    if not UnitOnTaxi then return false end
    local ok, v = pcall(UnitOnTaxi, "player")
    if not ok then return false end
    if issecretvalue and issecretvalue(v) then return nil end -- unknown
    return v and true or false
end

local function LeaveClick(self)
    local taxi = OnTaxi()
    if taxi == true then
        if TaxiRequestEarlyLanding then pcall(TaxiRequestEarlyLanding) end
        self:LockHighlight() -- request sent (Blizzard shows it the same way); cleared on hide
    elseif taxi == false then
        if VehicleExit then pcall(VehicleExit) end
    else
        -- can't tell: each call is a no-op in the other state
        if VehicleExit then pcall(VehicleExit) end
        if TaxiRequestEarlyLanding then pcall(TaxiRequestEarlyLanding) end
    end
end

local function CreateLeaveButton()
    local w = CreateFrame("Frame", "SAOFrames_LeaveVehicle", UIParent, "SecureHandlerStateTemplate")
    w:SetSize(32, 32)
    w:SetFrameStrata("MEDIUM")
    w:SetClampedToScreen(true)
    w:EnableMouse(false)
    -- default anchor (PlaceLeaveButton moves it next to bar 1 once bar 1 is laid out)
    if bars[1] then
        w:SetPoint("BOTTOMLEFT", bars[1].header, "BOTTOMRIGHT", 10, 0)
    else
        w:SetPoint("BOTTOM", UIParent, "BOTTOM", 300, 80)
    end
    local b = CreateFrame("Button", "SAOFrames_LeaveVehicleButton", w)
    b:SetAllPoints(w)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- steel square with a faint outline, like the SAO bar buttons
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(WHITE)
    bg:SetPoint("TOPLEFT", -2, 2)
    bg:SetPoint("BOTTOMRIGHT", 2, -2)
    bg:SetVertexColor(0.06, 0.07, 0.09, 0.85)
    local function Line(a1, x1, y1, a2, x2, y2, horiz)
        local t = b:CreateTexture(nil, "BORDER")
        t:SetTexture(WHITE)
        t:SetVertexColor(0.85, 0.9, 1, 0.3)
        t:SetPoint(a1, b, a1, x1, y1)
        t:SetPoint(a2, b, a2, x2, y2)
        if horiz then t:SetHeight(1) else t:SetWidth(1) end
    end
    Line("TOPLEFT", -2, 2, "TOPRIGHT", 2, 2, true)
    Line("BOTTOMLEFT", -2, -2, "BOTTOMRIGHT", 2, -2, true)
    Line("TOPLEFT", -2, 2, "BOTTOMLEFT", -2, -2)
    Line("TOPRIGHT", 2, 2, "BOTTOMRIGHT", 2, -2)
    -- cyan "X": two rotated bars (a font string "X" where textures can't rotate)
    b.cross = {}
    local okRot = true
    for k, deg in ipairs({ 45, -45 }) do
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetTexture(WHITE)
        t:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 1)
        t:SetPoint("CENTER")
        b.cross[k] = t
        if not (t.SetRotation and pcall(t.SetRotation, t, math.rad(deg))) then okRot = false end
    end
    if not okRot then
        for _, t in ipairs(b.cross) do t:Hide() end
        b.cross = nil
        local fs = b:CreateFontString(nil, "ARTWORK")
        Font(fs, 16)
        fs:SetPoint("CENTER", 0, 0)
        fs:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
        fs:SetText("X")
        b.crossText = fs
    end
    b:SetHighlightTexture(WHITE)
    local hl = b:GetHighlightTexture()
    if hl then hl:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 0.18) end
    b:SetScript("OnClick", LeaveClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(OnTaxi() == true and "Request stop" or "Leave vehicle")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnHide", function(self) self:UnlockHighlight() end)
    w.button = b
    w:Hide()
    local okD, err = pcall(RegisterStateDriver, w, "visibility", "[petbattle] hide; [canexitvehicle] show; hide")
    if not okD then LogErr("leave vehicle driver", err) end
    leaveBtn = w
end

-- Bar 1's right edge in UIParent units (nil if not resolved yet).
local function RightInUI(h)
    local r, es, ues = h:GetRight(), h:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if not (r and es and ues and ues > 0) then return nil end
    return r * es / ues
end

-- Size and place the wrapper (protected: out of combat only): 10 px right of bar 1, or left
-- of it when there is no room on the right; clamped to the screen either way.
local function PlaceLeaveButton()
    if not (leaveBtn and bars[1]) or InCombat() then return end
    local h = bars[1].header
    local s = Settings()
    local size = math.floor(((s and s[1].size) or 40) * 0.8 + 0.5)
    local sc = h:GetScale()
    if not sc or sc <= 0 then sc = 1 end
    leaveBtn:SetSize(size, size)
    leaveBtn:SetScale(sc)
    leaveBtn:SetClampedToScreen(true)
    leaveBtn:ClearAllPoints()
    local right, uiRight = RightInUI(h), UIParent:GetRight()
    if right and uiRight and right + math.max(40, 10 + size * sc) > uiRight then
        leaveBtn:SetPoint("BOTTOMRIGHT", h, "BOTTOMLEFT", -10, 0)
    else
        leaveBtn:SetPoint("BOTTOMLEFT", h, "BOTTOMRIGHT", 10, 0)
    end
    local b = leaveBtn.button
    if b and b.cross then
        local len, thick = size * 0.62, math.max(2, math.floor(size / 14 + 0.5))
        for _, t in ipairs(b.cross) do t:SetSize(len, thick) end
    end
end

-- Button positions for a bar, relative to the holder's BOTTOMLEFT (centres), and its size.
local function Positions(cfg, n)
    local size, sp = cfg.size, cfg.spacing
    local pos = {}
    if cfg.layout == "arc" then
        local R, span = cfg.arcRadius, cfg.arcSpan
        local step = 0
        if n > 1 then step = (span >= 360) and (360 / n) or (span / (n - 1)) end
        local minx, maxx, miny, maxy
        for i = 1, n do
            local a = math.rad(90 + ((n > 1 and span < 360) and span / 2 or 0) - (i - 1) * step)
            local x, y = R * math.cos(a), R * math.sin(a)
            pos[i] = { x, y }
            minx = math.min(minx or x, x); maxx = math.max(maxx or x, x)
            miny = math.min(miny or y, y); maxy = math.max(maxy or y, y)
        end
        local half = size / 2
        for i = 1, n do pos[i][1] = pos[i][1] - minx + half; pos[i][2] = pos[i][2] - miny + half end
        return pos, (maxx - minx) + size, (maxy - miny) + size
    end
    local cols = math.max(1, math.min(cfg.cols, n))
    local rows = math.ceil(n / cols)
    local W = cols * size + (cols - 1) * sp
    local H = rows * size + (rows - 1) * sp
    for i = 1, n do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        pos[i] = { col * (size + sp) + size / 2, H - (row * (size + sp) + size / 2) }
    end
    return pos, W, H
end

-- Run the visibility snippet now (out of combat) so empty slots follow slot/setting changes.
local function RunVis(b)
    local bar = bars[b]
    if not bar then return end
    local ok, err = pcall(bar.header.Execute, bar.header, SNIPPET_VIS)
    if not ok then LogErr("grid", err) end
end

RefreshGrid = function()
    if not active or not initDone then return end
    if InCombat() then pending.grid = true return end
    pending.grid = false
    local s = Settings()
    local on = (unlocked or dragging or (s and s.showGrid)) and 1 or 0
    for b = 1, NUM_BARS do
        local bar = bars[b]
        if bar then
            bar.header:SetAttribute("sao-grid", on)
            RunVis(b)
        end
    end
end

-- Bar 1's buttons past its count show on special pages / skyriding (SNIPPET_VIS): one row
-- of them right above the bar (below it when there's no room above), left-aligned (right-
-- aligned when the row would run off the right edge). The holder keeps the size of the n
-- normal buttons. Then the leave-vehicle button. Out of combat only (positions are static).
PlaceAround = function(b)
    if b ~= 1 or InCombat() then return end
    local bar, s = bars[1], Settings()
    if not (bar and s and bar.n) then PlaceLeaveButton() return end
    local h, cfg, n, W, H = bar.header, s[1], bar.n, bar.W, bar.H
    local size, sp = cfg.size, cfg.spacing
    local cnt = MAX_BUTTONS - n
    if cnt > 0 then
        local rowW = cnt * size + (cnt - 1) * sp
        local es, ues = h:GetEffectiveScale(), UIParent:GetEffectiveScale()
        local f = (es and ues and ues > 0) and es / ues or 1
        local top, left, uiTop, uiRight = h:GetTop(), h:GetLeft(), UIParent:GetTop(), UIParent:GetRight()
        local below = top and uiTop and (top + sp + size) * f > uiTop
        local x0 = 0
        if left and uiRight and (left + rowW) * f > uiRight then x0 = W - rowW end
        local y = below and -(sp + size / 2) or (H + sp + size / 2)
        for k = 1, cnt do
            local btn = bar.buttons[n + k]
            if btn then
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", h, "BOTTOMLEFT", x0 + (k - 1) * (size + sp) + size / 2, y)
            end
        end
    end
    PlaceLeaveButton()
end

local function LayoutBar(b)
    local bar, s = bars[b], Settings()
    if not (bar and s) then return end
    if InCombat() then pending.layout[b] = true return end
    pending.layout[b] = nil
    local h, cfg = bar.header, s[b]
    if b ~= 1 and not Enabled(b) then -- (bar 1 is never disabled)
        pcall(UnregisterStateDriver, h, "visibility")
        h:Hide()
        ShowMover(b, false)
        return
    end
    local n = math.max(1, math.min(cfg.buttons or MAX_BUTTONS, MAX_BUTTONS))
    local pos, W, H = Positions(cfg, n)
    h:SetScale(cfg.scale or 1)
    h:SetSize(math.max(W, 1), math.max(H, 1))
    for i, btn in ipairs(bar.buttons) do
        btn:SetSize(cfg.size, cfg.size)
        btn:ClearAllPoints()
        local p = pos[i]
        if p then
            btn:SetPoint("CENTER", h, "BOTTOMLEFT", p[1], p[2])
        else
            btn:SetPoint("CENTER", h, "CENTER", 0, 0)
        end
    end
    h:SetAttribute("sao-count", n)
    bar.n, bar.W, bar.H = n, W, H
    ApplyPos(b)
    pcall(RegisterStateDriver, h, "visibility", VisibilityConditions(b))
    if bar.mover then Dashes(bar.mover, math.floor(W + 0.5), math.floor(H + 0.5)) end
    ShowMover(b, unlocked)
    RunVis(b)
    if b == 1 then PlaceAround(1) end
    if ns.BarsOnLayout then
        local ok, err = pcall(ns.BarsOnLayout, h, b)
        if not ok then LogErr("on layout", err) end
    end
end

Layout = function(b)
    if not active or not initDone then return end
    if b then
        local ok, err = pcall(LayoutBar, b)
        if not ok then LogErr("layout " .. b, err) end
        return
    end
    for i = 1, NUM_BARS do
        local ok, err = pcall(LayoutBar, i)
        if not ok then LogErr("layout " .. i, err) end
    end
end

---------------------------------------------------------------------------
-- Key bindings
---------------------------------------------------------------------------

local function InPetBattle()
    if C_PetBattles and C_PetBattles.IsInBattle then
        local ok, v = pcall(C_PetBattles.IsInBattle)
        return ok and v == true
    end
    return false
end

-- Keys bound to ACTIONBUTTONn / MULTIACTIONBAR<x>BUTTONn click our buttons instead. The
-- template registers for AnyUp + LeftButtonDown, so a key press sends it a down click and a
-- release an up click, and its secure click handler fires on the one the
-- ActionButtonUseKeyDown CVar picks - same as Blizzard's buttons. EVERY key of every bar's
-- binding set is overridden while the module is on: keys of a disabled bar, or of buttons
-- past the bar's button count on bars 2-5, go to a do-nothing secure button of ours (the "sink") -
-- otherwise they would fall through to Blizzard's parked bars, whose ActionButtonDown /
-- MultiActionButtonDown use the action without checking that the button is shown. (An
-- override binding replaces the key's command whether or not its target reacts, so the sink
-- being hidden can't let a key through.) During pet battles bar 1's keys are given back
-- (Blizzard routes ACTIONBUTTON1-6 to the pet battle abilities).
local sink

local function Sink()
    if sink then return sink end
    if InCombat() then return nil end
    -- SecureActionButtonTemplate with no "type" attribute: its secure OnClick does nothing
    sink = CreateFrame("Button", "SAOFrames_BarsSink", UIParent, "SecureActionButtonTemplate")
    sink:SetSize(1, 1)
    sink:EnableMouse(false)
    sink:Hide()
    return sink
end

ApplyBindings = function()
    if not active or not initDone or not ClearOverrideBindings then return end
    if InCombat() then pending.bindings = true return end
    pending.bindings = false
    local s = Settings()
    local pet = InPetBattle()
    local sk = Sink()
    local sinkName = sk and sk:GetName()
    for b = 1, NUM_BARS do
        local bar = bars[b]
        if bar then
            local list, sig = {}, {}
            if not (b == 1 and pet) and GetBindingKey and SetOverrideBindingClick then
                local on = Enabled(b)
                local n = math.min((s and s[b].buttons) or MAX_BUTTONS, MAX_BUTTONS)
                -- bar 1: always its own 12 buttons (special pages use all 12; a trimmed
                -- button's cleared "type" makes its key do nothing in the normal state)
                if b == 1 then on, n = true, MAX_BUTTONS end
                for i = 1, MAX_BUTTONS do
                    local target = (on and i <= n and bar.buttons[i]) and bar.buttons[i]:GetName() or sinkName
                    if target then
                        local keys = { GetBindingKey(BAR_BIND[b] .. i) }
                        for _, key in ipairs(keys) do
                            if type(key) == "string" and key ~= "" then
                                list[#list + 1] = { key, target }
                                sig[#sig + 1] = key .. "=" .. ((target == sinkName) and "sink" or i)
                            end
                        end
                    end
                end
            end
            local str = table.concat(sig, ";")
            if str ~= bindSig[b] then
                bindSig[b] = str
                ClearOverrideBindings(bar.header)
                for _, kb in ipairs(list) do
                    pcall(SetOverrideBindingClick, bar.header, false, kb[1], kb[2], "LeftButton")
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Blizzard's bars (parked, never modified)
---------------------------------------------------------------------------

local function Contains(anc, f)
    local p, guard = f, 0
    while p and guard < 40 do
        if p == anc then return true end
        local ok, parent = pcall(p.GetParent, p)
        p = ok and parent or nil
        guard = guard + 1
    end
    return false
end

local function SafeToPark(f)
    for _, name in ipairs(KEEP_SHOWN) do
        local k = _G[name]
        if type(k) == "table" and k ~= f and k.GetParent and Contains(f, k) then
            LogErr("park", (f:GetName() or "?") .. " holds " .. name .. "; left visible")
            return false
        end
    end
    return true
end

local function ParkBlizzard()
    if not active then return end
    if InCombat() then pending.park = true return end
    pending.park = false
    local names = { _G.MainActionBar and "MainActionBar" or "MainMenuBar" }
    for _, n in ipairs(BLIZZ_BARS) do names[#names + 1] = n end
    for _, n in ipairs(names) do
        local f = _G[n]
        if type(f) == "table" and f.GetParent and f.SetParent then
            local p = f:GetParent()
            if p ~= hider and SafeToPark(f) then
                blizzHome[f] = p
                local ok, err = pcall(f.SetParent, f, hider)
                if not ok then LogErr("park " .. n, err) end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Fade (bars 2-5): alpha only, which protected frames accept in combat too
---------------------------------------------------------------------------

local fader = CreateFrame("Frame")
fader:Hide()
local fadeAcc = 0

local function FadeTarget(bar, s)
    if not s.fadeOOC or unlocked or combat or InCombat() then return 1 end
    if dragging then return 1 end
    local ok, over = pcall(bar.header.IsMouseOver, bar.header, 6, -6, -6, 6)
    if ok and over then return 1 end
    if GetCursorInfo then
        local okC, kind = pcall(GetCursorInfo)
        if okC and kind ~= nil then return 1 end
    end
    return s.fadeAlpha or 0.25
end

local function FadeStep()
    local s = Settings()
    if not s then return end
    for b = 2, NUM_BARS do
        local bar = bars[b]
        if bar then
            local a = FadeTarget(bar, s)
            if math.abs(bar.header:GetAlpha() - a) > 0.01 then bar.header:SetAlpha(a) end
        end
    end
end

fader:SetScript("OnUpdate", function(_, elapsed)
    fadeAcc = fadeAcc + elapsed
    if fadeAcc < 0.1 then return end
    fadeAcc = 0
    local ok, err = pcall(FadeStep)
    if not ok then LogErr("fade", err); fader:Hide() end
end)

ApplyFade = function()
    if not active or not initDone then return end
    local s = Settings()
    local on = s and s.fadeOOC
    if on then
        fader:Show()
        FadeStep()
    else
        fader:Hide()
        for b = 2, NUM_BARS do
            local bar = bars[b]
            if bar then bar.header:SetAlpha(1) end
        end
    end
end
ns.BarsApplyFade = function() ApplyFade() end

---------------------------------------------------------------------------
-- Exports
---------------------------------------------------------------------------

function ns.BarsToggle()
    local s = Settings()
    if not s then return end
    s.enabled = not s.enabled
    Print("SAO action bars " .. (s.enabled and "on" or "off") .. " - /reload to apply.")
end

function ns.BarsGet(b, key)
    local s = Settings()
    if b == nil then
        if type(key) ~= "string" then return nil end
        local cue = key:match("^cues%.(%w+)$")
        if cue then
            if CUE_DEFAULTS[cue] == nil then return nil end
            if s then return s.cues[cue] end
            return CUE_DEFAULTS[cue]
        end
        if GLOBAL_DEFAULTS[key] == nil then return nil end
        if s then return s[key] end
        return GLOBAL_DEFAULTS[key]
    end
    b = tonumber(b)
    local def = b and BAR_DEFAULTS[b]
    if not def or def[key] == nil then return nil end
    local v = s and s[b][key]
    if v == nil then v = def[key] end
    if key == "point" then return CopyPoint(v) end
    return v
end

local function Apply(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then LogErr("apply", err) end
end

function ns.BarsSet(b, key, value)
    local s = Settings()
    if not s or type(key) ~= "string" then return false end
    if b == nil then
        local cue = key:match("^cues%.(%w+)$")
        if cue then
            if CUE_DEFAULTS[cue] == nil or type(value) ~= "boolean" then return false end
            s.cues[cue] = value
            if ns.BarsApplyCues then Apply(ns.BarsApplyCues) end
            return true
        end
        local valid = GLOBAL_VALID[key]
        local v = valid and valid(value)
        if v == nil then return false end
        s[key] = v
        if key == "showGrid" then Apply(RefreshGrid)
        elseif key == "fadeOOC" or key == "fadeAlpha" then Apply(ApplyFade)
        end
        return true
    end
    b = tonumber(b)
    if not (b and BAR_DEFAULTS[b]) then return false end
    if b == 1 and key == "enabled" then return value == true end -- bar 1 can't be disabled
    local valid = BAR_VALID[key]
    local v = valid and valid(value)
    if v == nil then return false end
    local cfg = s[b]
    if key == "scale" and type(cfg.point) ~= "table" then cfg.point = CopyPoint(BAR_DEFAULTS[b].point) end
    if key == "scale" and type(cfg.point) == "table" and cfg.scale and cfg.scale > 0 and v ~= cfg.scale then
        -- keep the bar where it is on screen: the saved offsets are in the bar's own scale
        local f = cfg.scale / v
        cfg.point = { cfg.point[1], cfg.point[2], cfg.point[3] * f, cfg.point[4] * f }
    end
    cfg[key] = v
    if active and initDone then
        Layout(b)
        if key == "enabled" or key == "buttons" then ApplyBindings() end
    end
    return true
end

function ns.BarsReset()
    local s = Settings()
    if not s then return end
    if active and initDone and InCombat() then
        pending.reset = true
        Print("action bars reset after combat.")
        return "queued"
    end
    pending.reset = false
    for b = 1, NUM_BARS do
        for _, k in ipairs(LAYOUT_KEYS) do s[b][k] = BAR_DEFAULTS[b][k] end
        s[b].point = nil
    end
    if active and initDone then
        Layout()
        ApplyBindings()
    end
    return true
end

-- Only the saved positions (point) of every bar, back to the defaults.
function ns.BarsResetPositions()
    local s = Settings()
    if not s then return end
    if active and initDone and InCombat() then
        pending.resetPos = true
        Print("action bar positions reset after combat.")
        return "queued"
    end
    pending.resetPos = false
    for b = 1, NUM_BARS do s[b].point = nil end
    if active and initDone then
        for b = 1, NUM_BARS do
            if bars[b] then
                pcall(ApplyPos, b)
                if PlaceHandle then pcall(PlaceHandle, b) end
            end
        end
        pcall(PlaceAround, 1)
    end
    return true
end

-- True only when the module built its bars this session (enabled at login and not blocked).
function ns.BarsActive()
    return (active and initDone and bars[1] ~= nil) and true or false
end

function ns.BarsSetLocked(locked)
    unlocked = not locked
    if not active or not initDone then return end
    for b = 1, NUM_BARS do
        if bars[b] then ShowMover(b, unlocked and Enabled(b)) end
    end
    RefreshGrid()
    ApplyFade()
    if ns.BarsApplyCues then Apply(ns.BarsApplyCues) end
end

function ns.BarsButtons()
    local t = {}
    for i, btn in ipairs(allButtons) do t[i] = btn end
    return t
end

---------------------------------------------------------------------------
-- Init and events
---------------------------------------------------------------------------

local function Init()
    if initDone then return true end
    local s = Settings()
    if not s then return false end -- main addon's db not ready yet
    local blocker = ns.BarsBlockedBy()
    if s.enabled ~= true or blocker then
        if s.enabled == true and blocker then
            Print("SAO action bars are off while " .. blocker .. " is loaded.")
        end
        active = false
        initDone = true
        return true
    end
    if InCombat() then return false end -- buttons are made out of combat (REGEN_ENABLED retries)
    active = true
    local db = DB()
    if db then unlocked = db.locked == false end
    for b = 1, NUM_BARS do
        local ok, err = pcall(CreateBar, b)
        if not ok then LogErr("create bar " .. b, err) end
    end
    local okL, errL = pcall(CreateLeaveButton)
    if not okL then LogErr("leave vehicle button", errL) end
    pcall(PlaceLeaveButton) -- (Layout places it again beside bar 1)
    initDone = true
    ParkBlizzard()
    Layout()
    ApplyBindings()
    RefreshGrid()
    ApplyFade()
    return true
end

local function TryInit(tries)
    if initDone then return end
    local ok, done = pcall(Init)
    if not ok then LogErr("init", done) return end
    if not done and tries < 30 and C_Timer and not InCombat() then
        C_Timer.After(1, function() TryInit(tries + 1) end)
    end
end

-- Coalesce bursts (e.g. ACTIONBAR_SLOT_CHANGED for every slot) into one pass next frame.
local gridQueued
local function QueueGrid()
    if gridQueued then return end
    gridQueued = true
    C_Timer.After(0, function()
        gridQueued = false
        Apply(RefreshGrid)
    end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
                     "UPDATE_BINDINGS", "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID", "ACTIONBAR_SLOT_CHANGED",
                     "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_BONUS_ACTIONBAR",
                     "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE", "EDIT_MODE_LAYOUTS_UPDATED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then TryInit(0) return end
    if not initDone then
        if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then TryInit(0) end
        return
    end
    if not active then return end
    local ok, err = pcall(function()
        if event == "PLAYER_REGEN_DISABLED" then
            combat = true
            for b = 1, NUM_BARS do StopDrag(b) end
            if bars[2] then FadeStep() end
        elseif event == "PLAYER_REGEN_ENABLED" then
            combat = false
            if pending.reset and ns.BarsReset() ~= "queued" then Print("action bars reset.") end
            if pending.resetPos and ns.BarsResetPositions() ~= "queued" then Print("action bar positions reset.") end
            if pending.park then ParkBlizzard() end
            if pending.indices then ApplyIndices() end
            for b in pairs(pending.layout) do Layout(b) end
            if pending.bindings then ApplyBindings() end
            -- slots may have changed in combat (e.g. an action placed with the bars unlocked)
            RefreshGrid()
            ApplyFade()
        elseif event == "PLAYER_ENTERING_WORLD" or event == "EDIT_MODE_LAYOUTS_UPDATED" then
            ParkBlizzard()
            ApplyIndices()
            ApplyBindings()
            QueueGrid()
        elseif event == "UPDATE_BINDINGS" then
            ApplyBindings() -- signature guard: our own override changes don't loop
        elseif event == "PET_BATTLE_OPENING_START" or event == "PET_BATTLE_CLOSE" then
            ApplyBindings()
        elseif event == "ACTIONBAR_SHOWGRID" then
            dragging = true
            if InCombat() then pending.grid = true else QueueGrid() end
        elseif event == "ACTIONBAR_HIDEGRID" then
            dragging = false
            if InCombat() then pending.grid = true else QueueGrid() end
        elseif event == "ACTIONBAR_SLOT_CHANGED" then
            if InCombat() then pending.grid = true else QueueGrid() end
        else -- vehicle / override / bonus bar changed
            ApplyIndices()
            if not InCombat() then QueueGrid() end
        end
    end)
    if not ok then LogErr(event, err) end
end)
