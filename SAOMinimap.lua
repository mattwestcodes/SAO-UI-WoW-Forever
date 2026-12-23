-- SAO Frames: minimap button and the in-game "What's new" changelog window.
--
-- Minimap button: left-click opens the settings, right-click locks / unlocks the frames,
-- drag to move it around the minimap edge. /sao minimap hides or shows it.
-- Changelog: opened from the settings ("What's new") or /sao changelog. After an
-- update, chat says so once and the settings button is marked NEW until it's opened.

local ADDON, ns = ...

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local ACCENT = { 0.40, 0.85, 1.00 }

local function DB() return (ns.GetDB and ns.GetDB()) or SAOFramesDB end
local function Slash(cmd) if SlashCmdList.SAOFRAMES then SlashCmdList.SAOFRAMES(cmd) end end

local function AddonVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, v = pcall(get, ADDON, "Version")
    return ok and type(v) == "string" and v or "?"
end

---------------------------------------------------------------------------
-- Changelog window
---------------------------------------------------------------------------

local log

local function BuildChangelog()
    log = CreateFrame("Frame", "SAOFramesChangelog", UIParent)
    log:SetSize(520, 560)
    log:SetPoint("CENTER", 0, 10)
    log:SetFrameStrata("DIALOG")
    log:SetToplevel(true)
    log:SetClampedToScreen(true)
    log:SetMovable(true)
    log:EnableMouse(true)
    log:RegisterForDrag("LeftButton")
    log:SetScript("OnDragStart", log.StartMoving)
    log:SetScript("OnDragStop", log.StopMovingOrSizing)
    tinsert(UISpecialFrames, "SAOFramesChangelog") -- Escape closes it

    local bg = log:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 1)
    bg:SetGradient("VERTICAL", CreateColor(0.06, 0.07, 0.10, 0.96), CreateColor(0.13, 0.15, 0.19, 0.96))
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                            { "TOPLEFT", "BOTTOMLEFT", true }, { "TOPRIGHT", "BOTTOMRIGHT", true } }) do
        local t = log:CreateTexture(nil, "BORDER")
        t:SetColorTexture(0.88, 0.92, 0.96, 0.75)
        t:SetPoint(side[1]); t:SetPoint(side[2])
        if side[3] then t:SetWidth(1) else t:SetHeight(1) end
    end

    local title = log:CreateFontString(nil, "OVERLAY")
    title:SetFont(ns.fontPath or "Fonts\\FRIZQT__.TTF", 16, "")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText("SAO Frames")
    local sub = log:CreateFontString(nil, "OVERLAY")
    sub:SetFont(ns.fontPath or "Fonts\\FRIZQT__.TTF", 10, "")
    sub:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    sub:SetPoint("LEFT", title, "RIGHT", 8, -1)
    sub:SetText("WHAT'S NEW  -  v" .. AddonVersion())
    local rule = log:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    rule:SetPoint("TOPLEFT", 12, -36); rule:SetPoint("TOPRIGHT", -12, -36)
    rule:SetHeight(1)

    local close = CreateFrame("Button", nil, log)
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -10, -9)
    local cx = close:CreateFontString(nil, "OVERLAY")
    cx:SetFont("Fonts\\FRIZQT__.TTF", 12, "")
    cx:SetPoint("CENTER")
    cx:SetText("X")
    close:SetScript("OnClick", function() log:Hide() end)
    close:SetScript("OnEnter", function() cx:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3]) end)
    close:SetScript("OnLeave", function() cx:SetTextColor(1, 1, 1) end)

    -- Scrolling text (mouse wheel).
    local sf = CreateFrame("ScrollFrame", nil, log)
    sf:SetPoint("TOPLEFT", 18, -46)
    sf:SetPoint("BOTTOMRIGHT", -18, 16)
    local child = CreateFrame("Frame", nil, sf)
    child:SetWidth(484)
    sf:SetScrollChild(child)
    local text = child:CreateFontString(nil, "OVERLAY")
    text:SetFont(ns.fontPath or "Fonts\\FRIZQT__.TTF", 12, "")
    text:SetPoint("TOPLEFT")
    text:SetWidth(480)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetSpacing(3)
    text:SetTextColor(0.82, 0.86, 0.9)
    text:SetText(ns.CHANGELOG_TEXT or "No changelog found.")
    child:SetHeight(math.max(1, text:GetStringHeight() + 8))
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - delta * 40)))
    end)
    log:SetScript("OnShow", function()
        child:SetHeight(math.max(1, text:GetStringHeight() + 8))
        sf:SetVerticalScroll(0)
    end)
    log:Hide()
end

function ns.ShowChangelog()
    if not log then BuildChangelog() end
    if log:IsShown() then log:Hide() return end
    log:Show()
    log:Raise()
    local db = DB()
    if db then db.lastSeenVersion = AddonVersion() end
    if ns.RefreshWhatsNew then pcall(ns.RefreshWhatsNew) end
end

-- True while this version's changelog hasn't been opened yet.
function ns.HasUnseenChangelog()
    local db = DB()
    return db ~= nil and db.lastSeenVersion ~= AddonVersion()
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local button

local function PlaceButton()
    local db = DB()
    local angle = math.rad(db and db.minimapAngle or 215)
    local w, h = Minimap:GetWidth() / 2 + 5, Minimap:GetHeight() / 2 + 5
    local x, y = math.cos(angle), math.sin(angle)
    local okS, shape = pcall(function() return GetMinimapShape and GetMinimapShape() end)
    if okS and shape and shape ~= "ROUND" then
        -- square-ish minimaps (ElvUI, SexyMap...): ride the edge instead of a circle inside it
        local m = math.max(math.abs(x), math.abs(y))
        if m > 0 then x, y = x / m, y / m end
        x, y = x * (w - 10), y * (h - 10)
    else
        x, y = x * w, y * h
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function BuildButton()
    button = CreateFrame("Button", "SAOFrames_MinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    -- Same layout as the standard minimap addon buttons (LibDBIcon): gold tracking ring,
    -- dark round backing, round icon in the middle.
    local back = button:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    back:SetSize(24, 24)
    back:SetPoint("CENTER")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MEDIA .. "MinimapIcon")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(50, 50)
    ring:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            local db = DB()
            Slash(db and db.locked and "unlock" or "lock")
        else
            if SAOFrames_OnAddonCompartmentClick then SAOFrames_OnAddonCompartmentClick() else Slash("") end
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("SAO Frames", ACCENT[1], ACCENT[2], ACCENT[3])
        GameTooltip:AddLine("Left-click: settings", 1, 1, 1)
        local db = DB()
        GameTooltip:AddLine("Right-click: " .. ((db and db.locked) and "unlock frames to move them" or "lock frames"), 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
        if ns.HasUnseenChangelog() then
            GameTooltip:AddLine("New version - see What's new in the settings", 1, 0.82, 0.3)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Drag around the minimap edge.
    button:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            local db = DB()
            if db then db.minimapAngle = math.deg(math.atan2(cy - my, cx - mx)) % 360 end
            PlaceButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
end

function ns.UpdateMinimapButton()
    local db = DB()
    if not db then return end
    if db.minimapButton == false then
        if button then button:Hide() end
        return
    end
    if not button then BuildButton() end
    PlaceButton()
    button:Show()
end

---------------------------------------------------------------------------
-- Startup: show the button, and mention an update once.
---------------------------------------------------------------------------

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    local ok, err = pcall(ns.UpdateMinimapButton)
    if not ok and ns.LogError then ns.LogError("minimap button: " .. tostring(err)) end
    local db = DB()
    if not db then return end
    -- (a brand-new install is marked as seen by the main addon's Init)
    local v = AddonVersion()
    if db.lastSeenVersion ~= v and db.announcedVersion ~= v then
        db.announcedVersion = v -- say it once per version, not on every /reload
        print(("|cff66d9ffSAO Frames|r updated to v%s - type |cffffd27f/sao changelog|r or open the settings to see what's new."):format(v))
    end
end)
