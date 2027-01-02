local ADDON, ns = ...

-- SAO Frames: action bar look and live cues (style half of the SAO action bars; the core,
-- SAOBars.lua, creates the buttons from Blizzard's ActionBarButtonTemplate and calls in here).
--
-- The look mirrors the SAO stance bar: a dark steel square 2 px around a full-size icon
-- (texcoords 0.08-0.92, the round icon mask removed) with a faint 1 px outline. Blizzard's slot
-- art is set to alpha 0 (UpdateButtonArt is hooked too, though Mainline only calls it from
-- OnLoad). Blizzard's round spell FX (cast / interrupt / target reticle) are alpha 0, the
-- quick-keybind highlight is sized to the button, and both assisted-combat cues (the rotation
-- frame and the "next cast" ants, AssistedCombatHighlightFrame) are square outlines. An equipped item gets a thin green inner line (mirrors btn.Border). Hotkey
-- top-right, count bottom-right (SAO font), macro name hidden, subtle highlight / pushed,
-- cyan outline while checked. Cooldown numbers are the Cooldown frame's own countdown (the
-- client formats it, so it works when the cooldown is secret); we only restyle its font.
--
-- Cues (each toggled by db.saoBars.cues.*):
--   proc   - when Blizzard shows its spell activation alert on one of our buttons
--            (ActionButtonSpellAlertManager:ShowAlert), its alert frame is set to alpha 0 and
--            our cyan outline + pulsing glow + bar and diamond on its bottom edge is shown instead
--            (rings limited to half the bar spacing);
--            hidden again on HideAlert. Off = Blizzard's own alert, untouched.
--   range  - red tint over the icon, from ActionButton_UpdateRangeIndicator(btn, checksRange,
--            inRange). out of range = checksRange AND NOT inRange: the tint texture sits in a
--            gate frame whose alpha follows checksRange, the texture's own alpha follows
--            "not inRange", so the product is the AND even when both values are secret
--            (SetAlphaFromBoolean), without ever testing them in Lua.
--   mana   - blue tint over the icon from the button's UpdateUsable(action, isUsable, noMana).
--   cdText - countdown numbers on/off (SetHideCountdownNumbers), re-applied after Blizzard's
--            ActionButton_UpdateCooldownNumberHidden (which follows the countdownForCooldowns
--            CVar for every action button).
--
-- Rules kept here: no SetPoint/Show/Hide/SetAttribute/SetScale on the buttons or headers; only
-- the buttons' regions (textures / font strings), their non-protected child frames (cooldowns,
-- the assisted-combat frames) and our own mouse-disabled overlay frames are touched. Blizzard code is only hooked with
-- hooksecurefunc (global functions, the spell alert / assisted combat managers, and per-button
-- instance methods that Mixin copied onto our own buttons); no Blizzard method is ever called
-- to refresh them.
-- Our data lives in a local table keyed by button, never in fields on the button.

local ACCENT_R, ACCENT_G, ACCENT_B = 0.40, 0.85, 1.00 -- same accent as the stance bar / meter
local EDGE_R, EDGE_G, EDGE_B = 0.85, 0.90, 1.00
local STEEL_R, STEEL_G, STEEL_B = 0.06, 0.07, 0.09
local RANGE_R, RANGE_G, RANGE_B, RANGE_A = 0.90, 0.12, 0.12, 0.45
local MANA_R, MANA_G, MANA_B, MANA_A = 0.20, 0.40, 1.00, 0.40
local EQUIP_R, EQUIP_G, EQUIP_B = 0.30, 0.90, 0.40
local ASSIST_R, ASSIST_G, ASSIST_B = 0.55, 0.80, 1.00
local RING_A = { 0.55, 0.30, 0.14 } -- proc glow rings, nearest the edge first
local SWIPE_A = 0.80
local WHITE = "Interface\\Buttons\\WHITE8X8"

local data = {}      -- [button] = our per-button state
local list = {}      -- styled buttons, in creation order
local hooksDone

local function DB() return (ns.GetDB and ns.GetDB()) or SAOFramesDB end
local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function LogErr(where, err)
    if ns.LogError then pcall(ns.LogError, "action bar style (" .. where .. "): " .. tostring(err)) end
end

-- Cue switches (default on while the db isn't there yet).
local function Cue(key)
    local db = DB()
    local s = db and db.saoBars
    local c = type(s) == "table" and s.cues
    if type(c) ~= "table" then return true end
    return c[key] ~= false
end

local function Font(fs, size)
    local path = ns.fontPath or STANDARD_TEXT_FONT
    if not pcall(fs.SetFont, fs, path, size, "OUTLINE") or not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
end

-- Alpha from a yes/no that may be secret. Unknown (secret, and SetAlphaFromBoolean missing or
-- failing) -> `unknown` (default `yes`); the tints pass 0 so an unknown value shows nothing.
local function AlphaBool(obj, v, yes, no, unknown)
    if IsSecret(v) then
        if obj.SetAlphaFromBoolean and pcall(obj.SetAlphaFromBoolean, obj, v, yes, no) then return end
        if unknown == nil then unknown = yes end
        obj:SetAlpha(unknown)
    elseif v then
        obj:SetAlpha(yes)
    else
        obj:SetAlpha(no)
    end
end

---------------------------------------------------------------------------
-- Drawing helpers (same shapes as SAOStance.lua)
---------------------------------------------------------------------------

local function Diamond(parent, size, layer, sub)
    local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
    t:SetTexture(WHITE)
    t:SetSize(size, size)
    if t.SetRotation then pcall(t.SetRotation, t, math.pi / 4) end
    return t
end

-- (Re)anchor the four lines of an Outline `out` px outside `rel` (negative = inside).
local function PlaceOutline(lines, rel, out)
    local function Line(t, a1, x1, y1, a2, x2, y2)
        t:ClearAllPoints()
        t:SetPoint(a1, rel, a1, x1, y1)
        t:SetPoint(a2, rel, a2, x2, y2)
    end
    Line(lines[1], "TOPLEFT", -out, out, "TOPRIGHT", out, out)
    Line(lines[2], "BOTTOMLEFT", -out, -out, "BOTTOMRIGHT", out, -out)
    Line(lines[3], "TOPLEFT", -out, out, "BOTTOMLEFT", -out, -out)
    Line(lines[4], "TOPRIGHT", out, out, "BOTTOMRIGHT", out, -out)
end

-- A 1 px outline of four lines (top, bottom, left, right), `out` px outside `rel`.
local function Outline(parent, rel, out, layer, sub)
    local lines = {}
    for i = 1, 4 do
        local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
        t:SetTexture(WHITE)
        if i >= 3 then t:SetWidth(1) else t:SetHeight(1) end
        lines[i] = t
    end
    PlaceOutline(lines, rel, out)
    return lines
end

local function Tint(lines, r, g, b, a)
    for i = 1, #lines do lines[i]:SetVertexColor(r, g, b, a) end
end

local function SetAllAlpha(lines, a)
    for i = 1, #lines do lines[i]:SetAlpha(a) end
end

-- Non-secure, mouse-disabled overlay child of the button (our own frame).
local function Overlay(btn, rel, levelUp)
    local f = CreateFrame("Frame", nil, btn)
    f:SetAllPoints(rel)
    f:SetFrameLevel(btn:GetFrameLevel() + levelUp)
    f:EnableMouse(false)
    return f
end

---------------------------------------------------------------------------
-- Blizzard art
---------------------------------------------------------------------------

local function Hide0(t) if t and t.SetAlpha then pcall(t.SetAlpha, t, 0) end end

-- Regions of ActionButtonTemplate (Blizzard_ActionBar/Mainline/ActionButtonTemplate.xml) that
-- are plain art; all set to alpha 0. FlyoutBorderShadow only exists on some flavours.
local ART_KEYS = { "SlotArt", "SlotBackground", "Border", "NewActionTexture", "FlyoutBorderShadow",
                   "Name", "CooldownFlash" }

local function KillArt(btn)
    if btn.GetNormalTexture then Hide0(btn:GetNormalTexture()) end
    for i = 1, #ART_KEYS do Hide0(btn[ART_KEYS[i]]) end
end

-- Pushed / highlight / checked / flash textures as quiet SAO fills over the icon square.
-- UpdateButtonArt re-sets the pushed atlas and size, so this runs again after it.
local function StyleStateTextures(btn)
    local pt = btn.GetPushedTexture and btn:GetPushedTexture()
    if pt then
        pt:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.22)
        pt:ClearAllPoints()
        pt:SetAllPoints(btn)
    end
    local ht = btn.GetHighlightTexture and btn:GetHighlightTexture()
    if ht then
        ht:SetColorTexture(1, 1, 1, 0.14)
        ht:ClearAllPoints()
        ht:SetAllPoints(btn)
    end
    local ct = btn.GetCheckedTexture and btn:GetCheckedTexture()
    if ct then
        -- the engine shows this while checked (also between a click and Blizzard's PostClick);
        -- a faint cyan wash, the crisp cyan outline is ours (see OnSetChecked)
        ct:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.12)
        ct:ClearAllPoints()
        ct:SetAllPoints(btn)
    end
    if btn.Flash then -- auto-attack / auto-repeat blink (shown/hidden by Blizzard's OnUpdate)
        btn.Flash:SetColorTexture(1, 0.25, 0.25, 0.28)
        btn.Flash:ClearAllPoints()
        btn.Flash:SetAllPoints(btn)
    end
    if btn.InsufficientResourceFlash then
        btn.InsufficientResourceFlash:SetColorTexture(MANA_R, MANA_G, MANA_B, 0.35)
        btn.InsufficientResourceFlash:ClearAllPoints()
        btn.InsufficientResourceFlash:SetAllPoints(btn)
    end
    if btn.SpellHighlightTexture then -- pulsed by SpellHighlightAnim (spellbook hover)
        btn.SpellHighlightTexture:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.35)
        btn.SpellHighlightTexture:ClearAllPoints()
        btn.SpellHighlightTexture:SetAllPoints(btn)
    end
end

---------------------------------------------------------------------------
-- Per-button decor
---------------------------------------------------------------------------

local function BuildDecor(btn, d)
    -- steel frame + faint outline (like SAOStance's Decorate)
    d.bg = btn:CreateTexture(nil, "BACKGROUND", nil, -7)
    d.bg:SetTexture(WHITE)
    d.bg:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
    d.bg:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
    d.bg:SetVertexColor(STEEL_R, STEEL_G, STEEL_B, 0.85)
    d.lines = Outline(btn, btn, 2, "OVERLAY", 1)
    Tint(d.lines, EDGE_R, EDGE_G, EDGE_B, 0.3)

    -- checked: crisp cyan outline on the same spot
    d.check = Outline(btn, btn, 2, "OVERLAY", 2)
    Tint(d.check, ACCENT_R, ACCENT_G, ACCENT_B, 0.9)
    SetAllAlpha(d.check, 0)

    -- equipped item: thin green line inside the steel frame (between the outline and the
    -- icon), where Blizzard would show its green slot border (btn.Border, kept at alpha 0)
    d.equip = Outline(btn, btn, 1, "OVERLAY", 1)
    Tint(d.equip, EQUIP_R, EQUIP_G, EQUIP_B, 0.9)
    SetAllAlpha(d.equip, 0)

    -- tints over the icon (own frames, just above the button; cooldowns sit above them)
    local icon = d.icon
    d.manaF = Overlay(btn, icon, 1)
    d.manaT = d.manaF:CreateTexture(nil, "ARTWORK")
    d.manaT:SetAllPoints(d.manaF)
    d.manaT:SetColorTexture(MANA_R, MANA_G, MANA_B, 1)
    d.manaT:SetAlpha(0)
    d.rangeF = Overlay(btn, icon, 1) -- gate: alpha follows checksRange
    d.rangeF:SetAlpha(0)
    d.rangeT = d.rangeF:CreateTexture(nil, "ARTWORK", nil, 1)
    d.rangeT:SetAllPoints(d.rangeF)
    d.rangeT:SetColorTexture(RANGE_R, RANGE_G, RANGE_B, 1)
    d.rangeT:SetAlpha(0)

    -- proc: accent outline, soft glow rings, bar + diamond on the bottom edge; pulses.
    -- Ring offsets follow the bar's spacing (LayoutProc) so nothing reaches the neighbours.
    local p = Overlay(btn, btn, 4)
    d.proc = p
    d.procEdge = Outline(p, btn, 2, "OVERLAY", 3)
    Tint(d.procEdge, ACCENT_R, ACCENT_G, ACCENT_B, 1)
    d.procRings = {}
    for k = 1, #RING_A do
        local ring = Outline(p, btn, 2 + k, "OVERLAY", 3 - k)
        Tint(ring, ACCENT_R, ACCENT_G, ACCENT_B, RING_A[k])
        d.procRings[k] = ring
    end
    local wash = p:CreateTexture(nil, "ARTWORK")
    wash:SetAllPoints(btn)
    wash:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.10)
    wash:SetBlendMode("ADD")
    -- like SAOStance's active marker (2 px bar inset 3 px, 5 px diamond on it), but on the
    -- button's bottom inner edge instead of below it
    local halo = p:CreateTexture(nil, "OVERLAY", nil, 4)
    halo:SetTexture(WHITE)
    halo:SetHeight(2)
    halo:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 3, 0)
    halo:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 0)
    halo:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 0.9)
    d.halo = halo
    d.diamond = Diamond(p, 5, "OVERLAY", 5)
    d.diamond:SetPoint("CENTER", btn, "BOTTOM", 0, 1)
    d.diamond:SetVertexColor(ACCENT_R, ACCENT_G, ACCENT_B, 1)
    local ag = p:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.5)
    a:SetDuration(0.6)
    if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
    d.pulse = ag
    p:Hide()
end

-- Fonts / hotkey anchor scaled to the button size (runs at skin time and after layouts).
local function Resize(btn, d)
    local w = btn:GetWidth()
    if IsSecret(w) or type(w) ~= "number" or w <= 0 then w = 40 end
    if w == d.size then return end
    d.size = w
    if btn.HotKey then
        Font(btn.HotKey, w >= 36 and 10 or 9)
        btn.HotKey:SetTextColor(0.85, 0.9, 0.95)
    end
    if btn.Count then
        Font(btn.Count, w >= 36 and 11 or 10)
        btn.Count:SetTextColor(1, 1, 1)
        btn.Count:ClearAllPoints()
        btn.Count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    end
    d.cdFont = nil -- restyle the countdown at the new size
end

-- Re-anchor the hotkey after Blizzard's UpdateHotkeys (which anchors it TOPRIGHT -4,-5 and
-- sizes it to the frame); font string regions only.
local function PlaceHotkey(btn)
    local hk = btn.HotKey
    if not hk then return end
    local w = btn:GetWidth()
    if IsSecret(w) or type(w) ~= "number" then w = 40 end
    hk:SetWidth(math.max(w - 4, 8)) -- height left as Blizzard set it (gamepad glyphs are taller)
    hk:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
end

local function BarSpacing(bar)
    local db = DB()
    local s = db and db.saoBars
    local c = type(s) == "table" and s[bar]
    local sp = type(c) == "table" and tonumber(c.spacing)
    return sp or 6
end

-- Proc rings: at most max(1, floor(spacing / 2)) px outside the button; rings that don't fit
-- fold inward (an inner glow) so the cue keeps its weight on tight bars.
local function LayoutProc(btn, d)
    local maxOut = math.max(1, math.floor(BarSpacing(d.bar) / 2))
    local edgeOut = math.min(2, maxOut)
    PlaceOutline(d.procEdge, btn, edgeOut)
    local inner = 0
    for k = 1, #d.procRings do
        local o = edgeOut + k
        if o > maxOut then
            inner = inner + 1
            o = edgeOut - inner
        end
        PlaceOutline(d.procRings[k], btn, o)
    end
    local ds = maxOut >= 3 and 5 or 4 -- the diamond's lower tip stays within ~the steel frame
    d.diamond:SetSize(ds, ds)
end

-- Cooldown frames: full icon square, and their own level above our tints (+1) but below
-- the proc overlay (+4); the template's useParentLevel would put our tints over the swipe
-- and the countdown. Hotkey / count live in TextOverlayContainer (frameLevel 500), above all.
-- chargeCooldown may appear later, so this is re-run after layouts.
local CD_KEYS = { "cooldown", "chargeCooldown", "lossOfControlCooldown" }

local function StyleCooldowns(btn, d)
    d.cdSeen = d.cdSeen or {}
    local lvl = btn:GetFrameLevel()
    for k = 1, #CD_KEYS do
        local cd = btn[CD_KEYS[k]]
        if cd and cd.SetAllPoints then
            if not d.cdSeen[cd] then
                d.cdSeen[cd] = true
                cd:ClearAllPoints()
                cd:SetAllPoints(d.icon)
                if k == 1 then
                    pcall(cd.SetSwipeColor, cd, 0, 0, 0, SWIPE_A)
                    pcall(cd.SetDrawBling, cd, false)
                end
            end
            if cd.SetUsingParentLevel then pcall(cd.SetUsingParentLevel, cd, false) end
            if cd.SetFrameLevel then cd:SetFrameLevel(lvl + 2) end
        end
    end
    d.manaF:SetFrameLevel(lvl + 1)
    d.rangeF:SetFrameLevel(lvl + 1)
    d.proc:SetFrameLevel(lvl + 4)
end

-- Assisted-combat rotation highlight (created lazily by Blizzard's
-- UpdateAssistedCombatRotationFrame, which Update calls): its round art goes to alpha 0 and a
-- square SAO outline drawn in the frame takes its place (dim while idle, bright in combat via
-- ActiveFrame), so Blizzard still decides when it shows. The frame is a plain Frame
-- (ActionBarButtonAssistedCombatRotationTemplate, no secure template), so it is placed even in
-- combat; only the button under it is protected.
local function PlaceAssist(f, btn)
    f:ClearAllPoints()
    f:SetAllPoints(btn)
    f:SetFrameLevel(btn:GetFrameLevel() + 3)
end

local function OnAssistEvent(self)
    local btn = self:GetParent()
    if btn and data[btn] then PlaceAssist(self, btn) end -- after its own PEW / regen handling
end

local function StyleAssisted(btn, d, relayout)
    local f = btn.AssistedCombatRotationFrame
    if not f then return end
    if d.assistF ~= f then
        d.assistF = f
        relayout = true
        Hide0(f.InactiveTexture)
        local af = f.ActiveFrame
        if af then
            Hide0(af.Border)
            Hide0(af.Glow)
        end
        Tint(Outline(f, btn, 1, "OVERLAY", 6), ASSIST_R, ASSIST_G, ASSIST_B, 0.45)
        if af then Tint(Outline(af, btn, 0, "OVERLAY", 6), ASSIST_R, ASSIST_G, ASSIST_B, 1) end
        if f.HookScript then
            f:HookScript("OnShow", OnAssistEvent)
            f:HookScript("OnEvent", OnAssistEvent)
        end
    end
    if relayout then PlaceAssist(f, btn) end
end

-- Assisted-combat "next cast" highlight (AssistedCombatManager:SetAssistedHighlightFrameShown
-- creates it lazily: a 66x66 ants flipbook centred on the button, spilling over neighbours).
-- The flipbook goes to alpha 0 and a square outline drawn in that frame (anchored to the
-- button) replaces it, so Blizzard's Show/Hide still drives it. Plain Frame: safe in combat.
local function StyleHighlight(btn, d)
    local f = btn.AssistedCombatHighlightFrame
    if not f or d.hlF == f then return end
    d.hlF = f
    Hide0(f.Flipbook)
    Tint(Outline(f, btn, 2, "OVERLAY", 7), ASSIST_R, ASSIST_G, ASSIST_B, 1)
    Tint(Outline(f, btn, 1, "OVERLAY", 7), ASSIST_R, ASSIST_G, ASSIST_B, 0.5)
    f:SetFrameLevel(btn:GetFrameLevel() + 3) -- Blizzard's end-caps level may sit under our frame
end

-- Blizzard's per-button spell effects are round; the SAO square has its own cues.
-- The cast / interrupt / target-reticle frames keep running but are invisible; since the cast
-- fill is hidden, the swipe Blizzard turns off for casts is put back (OnCastAnim*).
local function StyleFx(btn, d, relayout)
    Hide0(btn.SpellCastAnimFrame)
    Hide0(btn.InterruptDisplay)
    Hide0(btn.TargetReticleAnimFrame)
    local qk = btn.QuickKeybindHighlightTexture -- SetAtlas in quick-keybind mode keeps points
    if qk then
        qk:ClearAllPoints()
        qk:SetAllPoints(btn)
    end
    StyleAssisted(btn, d, relayout)
    StyleHighlight(btn, d)
end

-- Equipped item: Blizzard's Update shows btn.Border (alpha 0 here) for IsEquippedAction.
local function SyncEquip(btn, d)
    local b = btn.Border
    SetAllAlpha(d.equip, (b and b:IsShown()) and 1 or 0)
end

-- Everything that depends on the bar layout (spacing, levels, lazily created children).
local function LayoutFx(btn, d)
    StyleCooldowns(btn, d)
    LayoutProc(btn, d)
    StyleFx(btn, d, true)
end

---------------------------------------------------------------------------
-- Cues
---------------------------------------------------------------------------

local function CountdownString(cd)
    if cd.GetCountdownFontString then
        local ok, fs = pcall(cd.GetCountdownFontString, cd)
        if ok and fs then return fs end
    end
    for i = 1, select("#", cd:GetRegions()) do
        local r = select(i, cd:GetRegions())
        if r and r.GetObjectType and r:GetObjectType() == "FontString" then return r end
    end
end

local function ApplyCdText(btn, d)
    local cd = btn.cooldown
    if not cd then return end
    local on = Cue("cdText")
    pcall(cd.SetHideCountdownNumbers, cd, not on)
    if on and d.cdFont ~= d.size then
        local fs = CountdownString(cd)
        if fs then
            local sz = math.floor((d.size or 40) * 0.36 + 0.5)
            if sz < 10 then sz = 10 elseif sz > 16 then sz = 16 end
            Font(fs, sz)
            fs:SetTextColor(1, 1, 1)
            d.cdFont = d.size
        end
    end
end

local function ProcOn(d)
    if not d.procShown then
        d.procShown = true
        d.proc:Show()
        d.pulse:Play()
    end
end

local function ProcOff(d)
    if d.procShown then
        d.procShown = false
        d.pulse:Stop()
        d.proc:Hide()
    end
end

-- After Blizzard shows/hides its alert on the button (frame in btn.SpellActivationAlert; the
-- assisted-combat variant lives elsewhere and is left alone).
local function SyncProc(btn, d)
    local alert = btn.SpellActivationAlert
    local shown = alert and alert:IsShown()
    if Cue("proc") then
        if alert then alert:SetAlpha(0) end
        if shown then ProcOn(d) else ProcOff(d) end
    else
        if alert then alert:SetAlpha(1) end
        ProcOff(d)
    end
end

local function OnShowAlert(_, btn)
    local d = data[btn]
    if d then SyncProc(btn, d) end
end

-- ActionButton_UpdateRangeIndicator(self, checksRange, inRange): global, shared with Blizzard's
-- own bars, so the first thing is the table lookup.
local function OnRange(btn, checksRange, inRange)
    local d = data[btn]
    if not d then return end
    AlphaBool(d.rangeF, checksRange, 1, 0, 0)
    AlphaBool(d.rangeT, inRange, 0, RANGE_A, 0)
end

-- Fresh range query (used by BarsApplyCues; events keep it current afterwards).
local function QueryRange(btn, d)
    local f = (C_ActionBar and C_ActionBar.IsActionInRange) or IsActionInRange
    local action = btn.action
    if not f or IsSecret(action) or action == nil then d.rangeF:SetAlpha(0) return end
    local ok, r = pcall(f, action)
    if not ok then d.rangeF:SetAlpha(0) return end
    if IsSecret(r) then
        d.rangeF:SetAlpha(1)
        AlphaBool(d.rangeT, r, 0, RANGE_A, 0)
    elseif r == nil then
        d.rangeF:SetAlpha(0) -- no range check for this action
    else
        d.rangeF:SetAlpha(1)
        d.rangeT:SetAlpha((r and r ~= 0) and 0 or RANGE_A)
    end
end

local function UsableCall(action)
    local f = C_ActionBar and C_ActionBar.IsUsableAction
    if f then return pcall(f, action) end
    return false
end

-- btn:UpdateUsable(action, isUsable, notEnoughMana): the values come from ACTION_USABLE_CHANGED
-- (may be secret) or are nil when Blizzard looked them up itself - then we do the same.
local function OnUsable(btn, _, _, notEnoughMana)
    local d = data[btn]
    if not d then return end
    local m = notEnoughMana
    if not IsSecret(m) and m == nil then
        local action = btn.action
        if IsSecret(action) or action == nil then d.manaT:SetAlpha(0) return end
        local ok, _, noMana = UsableCall(action)
        if not ok then d.manaT:SetAlpha(0) return end
        m = noMana
    end
    AlphaBool(d.manaT, m, MANA_A, 0, 0)
end

-- Tints only over a visible icon (Blizzard hides the icon on empty slots) and when enabled.
local function SyncTintFrames(btn, d)
    local iconShown = d.icon and d.icon:IsShown()
    d.manaF:SetShown((iconShown and Cue("mana")) and true or false)
    d.rangeF:SetShown((iconShown and Cue("range")) and true or false)
end

local function OnUpdateHook(btn)
    local d = data[btn]
    if d then
        SyncTintFrames(btn, d)
        SyncEquip(btn, d)
        StyleAssisted(btn, d) -- Update may just have created it
        StyleHighlight(btn, d)
    end
end

local function OnSetChecked(btn)
    local d = data[btn]
    if not d then return end
    local c = btn:GetChecked()
    if IsSecret(c) then
        for i = 1, #d.check do AlphaBool(d.check[i], c, 1, 0, 0) end
    else
        SetAllAlpha(d.check, c and 1 or 0)
    end
end

local function OnButtonArt(btn)
    if not data[btn] then return end
    KillArt(btn)
    StyleStateTextures(btn)
end

local function OnHotkeys(btn)
    if data[btn] then PlaceHotkey(btn) end
end

local function OnCdNumbers(btn)
    local d = data[btn]
    if d then ApplyCdText(btn, d) end
end

-- Swipe colour: PlaySpellCastAnim sets it to alpha 0 for casts / channels / empowers (the
-- cast fill shows progress instead - hidden here, so the GCD would vanish); SpellCastAnimFrame's
-- OnHide (reached from StopSpellCastAnim, the end burst and interrupts) puts back 0.64. Those
-- are the only two setters on action buttons; both get our darker swipe back right after.
local function RestoreSwipe(btn)
    local cd = btn and data[btn] and btn.cooldown
    if cd and cd.SetSwipeColor then pcall(cd.SetSwipeColor, cd, 0, 0, 0, SWIPE_A) end
end

local function OnCastAnimPlay(btn) RestoreSwipe(btn) end

local function OnCastAnimHide(self) RestoreSwipe(self:GetParent()) end

local function OnHighlightShown(_, btn)
    local d = btn and data[btn]
    if d then StyleHighlight(btn, d) end
end

local function InstallGlobalHooks()
    if hooksDone then return end
    hooksDone = true
    local mgr = ActionButtonSpellAlertManager
    if mgr and mgr.ShowAlert then hooksecurefunc(mgr, "ShowAlert", OnShowAlert) end
    if mgr and mgr.HideAlert then hooksecurefunc(mgr, "HideAlert", OnShowAlert) end
    if ActionButton_UpdateRangeIndicator then hooksecurefunc("ActionButton_UpdateRangeIndicator", OnRange) end
    if ActionButton_UpdateCooldownNumberHidden then
        hooksecurefunc("ActionButton_UpdateCooldownNumberHidden", OnCdNumbers)
    end
    local acm = AssistedCombatManager -- creates AssistedCombatHighlightFrame here, lazily
    if acm and acm.SetAssistedHighlightFrameShown then
        hooksecurefunc(acm, "SetAssistedHighlightFrameShown", OnHighlightShown)
    end
end

-- One styling step with its own error boundary (a failure doesn't skip the rest).
local function Try(where, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then LogErr(where, err) end
end

local function HookMethod(btn, name, fn)
    if type(btn[name]) == "function" then
        local ok, err = pcall(hooksecurefunc, btn, name, fn)
        if not ok then LogErr("hook " .. name, err) end
    end
end

---------------------------------------------------------------------------
-- Exports
---------------------------------------------------------------------------

-- Skin one SAO action button (out of combat; idempotent).
function ns.BarsStyleButton(btn, barIndex, i)
    if not btn then return end
    local d = data[btn]
    if d then
        d.bar, d.index = barIndex, i
        local ok, err = pcall(function()
            Resize(btn, d)
            PlaceHotkey(btn)
            ApplyCdText(btn, d)
            LayoutFx(btn, d)
        end)
        if not ok then LogErr("restyle " .. tostring(barIndex) .. "/" .. tostring(i), err) end
        return
    end
    local ok, err = pcall(function()
        InstallGlobalHooks()
        d = { bar = barIndex, index = i, icon = btn.icon }
        KillArt(btn)
        local icon = d.icon
        if icon then
            if btn.IconMask and icon.RemoveMaskTexture then pcall(icon.RemoveMaskTexture, icon, btn.IconMask) end
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            icon:ClearAllPoints()
            icon:SetAllPoints(btn)
        else
            d.icon = btn -- degenerate: anchor tints to the button
        end
        StyleStateTextures(btn)
        BuildDecor(btn, d)
        data[btn] = d
        list[#list + 1] = btn

        -- hooks first: the restyle branch never installs them, so a later failure must not
        -- leave the button unhooked
        HookMethod(btn, "UpdateButtonArt", OnButtonArt)
        HookMethod(btn, "UpdateHotkeys", OnHotkeys)
        HookMethod(btn, "UpdateUsable", OnUsable)
        HookMethod(btn, "Update", OnUpdateHook)
        HookMethod(btn, "SetChecked", OnSetChecked)
        HookMethod(btn, "PlaySpellCastAnim", OnCastAnimPlay)
        if btn.SpellCastAnimFrame and btn.SpellCastAnimFrame.HookScript then
            Try("hook cast OnHide", btn.SpellCastAnimFrame.HookScript, btn.SpellCastAnimFrame,
                "OnHide", OnCastAnimHide)
        end

        -- cooldowns cover the full icon (template insets them 2-3 px for the round art) and
        -- get their own level over the tints; proc geometry from the bar spacing; Blizzard FX
        local tag = " " .. tostring(barIndex) .. "/" .. tostring(i)
        Try("layout" .. tag, LayoutFx, btn, d)
        Try("resize" .. tag, Resize, btn, d)
        Try("hotkey" .. tag, PlaceHotkey, btn)
        Try("cd text" .. tag, ApplyCdText, btn, d)
        Try("tints" .. tag, SyncTintFrames, btn, d)
        Try("equip" .. tag, SyncEquip, btn, d)
        Try("checked" .. tag, OnSetChecked, btn)
        Try("usable" .. tag, OnUsable, btn)
        Try("range" .. tag, QueryRange, btn, d)
        Try("proc" .. tag, SyncProc, btn, d)
    end)
    if not ok then LogErr("button " .. tostring(barIndex) .. "/" .. tostring(i), err) end
end

-- Bar chrome is the core's (shown only while unlocked); nothing extra when locked.
function ns.BarsStyleBar(holder, barIndex)
end

-- After a layout: button sizes may have changed -> fonts / hotkey / countdown size.
function ns.BarsOnLayout(holder, barIndex)
    for n = 1, #list do
        local btn = list[n]
        local d = data[btn]
        if d and (barIndex == nil or d.bar == barIndex) then
            local ok, err = pcall(function()
                Resize(btn, d)
                PlaceHotkey(btn)
                ApplyCdText(btn, d)
                LayoutFx(btn, d)
            end)
            if not ok then LogErr("layout", err) end
        end
    end
end

-- Re-read db.saoBars.cues and refresh every styled button.
function ns.BarsApplyCues()
    for n = 1, #list do
        local btn = list[n]
        local d = data[btn]
        local ok, err = pcall(function()
            SyncTintFrames(btn, d)
            SyncEquip(btn, d)
            OnUsable(btn)
            QueryRange(btn, d)
            SyncProc(btn, d)
            ApplyCdText(btn, d)
            StyleHighlight(btn, d) -- created lazily by AssistedCombatManager
        end)
        if not ok then LogErr("cues", err) end
    end
end
