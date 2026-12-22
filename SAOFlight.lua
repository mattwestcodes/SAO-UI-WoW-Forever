-- SAO Frames: flight timer.
--
-- While you're on a flight path, an SAO-styled bar shows where you're headed, the time
-- left and your progress. Each route's time is learned the first time you fly it
-- (that first trip shows the time elapsed instead) and saved per character account.
-- Movable with the other frames while unlocked (/sao unlock). /sao flight turns it off.

local ADDON, ns = ...

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local W, H = 260, 24
local DEFAULT_POINT = { "TOP", UIParent, "TOP", 0, -150 }

local function DB() return (ns.GetDB and ns.GetDB()) or SAOFramesDB end

local function Font(fs, size)
    local path = ns.fontPath or STANDARD_TEXT_FONT
    if not pcall(fs.SetFont, fs, path, size, "OUTLINE") or not fs:GetFont() then
        fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
end

local function Clock(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

-- Taxi node names can carry the zone after a comma ("Ironforge, Dun Morogh"); keep the town.
local function Short(name)
    if type(name) ~= "string" then return nil end
    return (name:match("^([^,]+)") or name)
end

---------------------------------------------------------------------------
-- The bar
---------------------------------------------------------------------------

local bar

local function SavePosition()
    local db = DB()
    if not db then return end
    local p, _, rp, x, y = bar:GetPoint(1)
    if p then db.flightPos = { p, rp, x, y } end
end

local function ApplyPosition()
    local db = DB()
    bar:ClearAllPoints()
    local p = db and db.flightPos
    if p then
        bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        bar:SetPoint(unpack(DEFAULT_POINT))
    end
end

local function Build()
    bar = CreateFrame("Frame", "SAOFrames_FlightTimer", UIParent)
    bar:SetSize(W, H + 18)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:EnableMouse(false)

    local sb = CreateFrame("StatusBar", nil, bar)
    sb:SetPoint("BOTTOMLEFT")
    sb:SetSize(W, H)
    sb:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    sb:SetStatusBarColor(0.40, 0.85, 1.00)
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    local bg = sb:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(MEDIA .. "Power")
    bg:SetVertexColor(0, 0, 0, 0.7)
    local mask = sb:CreateMaskTexture()
    mask:SetAllPoints()
    mask:SetTexture(MEDIA .. "PowerMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    sb:GetStatusBarTexture():AddMaskTexture(mask)
    local border = sb:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture(MEDIA .. "PowerBorder")
    border:SetVertexColor(0.88, 0.92, 0.96, 0.5)
    bar.sb = sb

    local textLayer = CreateFrame("Frame", nil, sb)
    textLayer:SetAllPoints()
    textLayer:SetFrameLevel(sb:GetFrameLevel() + 2)
    bar.time = textLayer:CreateFontString(nil, "OVERLAY")
    Font(bar.time, 11)
    bar.time:SetPoint("RIGHT", sb, "RIGHT", -12, 0)
    bar.state = textLayer:CreateFontString(nil, "OVERLAY")
    Font(bar.state, 10)
    bar.state:SetPoint("LEFT", sb, "LEFT", 12, 0)
    bar.state:SetTextColor(0.85, 0.9, 0.95)

    -- destination above the bar, SAO system-label style
    bar.dest = bar:CreateFontString(nil, "OVERLAY")
    Font(bar.dest, 12)
    bar.dest:SetPoint("BOTTOMLEFT", sb, "TOPLEFT", 4, 3)
    bar.dest:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    bar.dest:SetJustifyH("LEFT")
    bar.dest:SetWordWrap(false)

    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self)
        local db = DB()
        if db and db.locked then return end
        self:StartMoving()
        if ns.SnapPreview then pcall(ns.SnapPreview, self) end
    end)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local db = DB()
        if db and db.snap and ns.SnapToGrid then pcall(ns.SnapToGrid, self) end
        SavePosition()
    end)
    bar:EnableMouse(false) -- (drag scripts turn the mouse on; only while unlocked)
    ApplyPosition()
    bar:Hide()
end

---------------------------------------------------------------------------
-- Flight tracking
---------------------------------------------------------------------------

local pending   -- { from, to } chosen at the flight master
local flight    -- { from, to, start, known } while in the air
local preview   -- true while unlocked and not flying (placement preview)

local function RouteKey(from, to) return (from or "?") .. " > " .. (to or "?") end

local function Refresh()
    if not bar then return end
    if flight then
        local elapsed = GetTime() - flight.start
        bar.dest:SetText("|cff66d9ffFLIGHT|r  " .. (Short(flight.to) or "Unknown destination"))
        if flight.known and flight.known > 0 then
            local left = flight.known - elapsed
            bar.sb:SetValue(math.min(1, elapsed / flight.known))
            bar.time:SetText(left > 0 and Clock(left) or "arriving")
            bar.state:SetText("time left")
        else
            bar.sb:SetValue(0)
            bar.time:SetText(Clock(elapsed))
            bar.state:SetText("first flight - learning route")
        end
    elseif preview then
        bar.dest:SetText("|cff66d9ffFLIGHT|r  Destination")
        bar.sb:SetValue(0.6)
        bar.time:SetText("1:23")
        bar.state:SetText("drag to move")
    end
end

local ticker = CreateFrame("Frame")
ticker:Hide()
local acc = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < 0.2 then return end
    acc = 0
    if flight and not UnitOnTaxi("player") and GetTime() - flight.start > 2 then
        -- landed without a control-gained event (e.g. loading screen): finish here
        ns.FlightLanded()
        return
    end
    Refresh()
end)

local function Enabled()
    local db = DB()
    return db and db.flightTimer ~= false
end

local function StartFlight()
    if flight or not Enabled() then return end
    local db = DB()
    local from, to = pending and pending.from, pending and pending.to
    pending = nil
    local known = db and db.flightTimes and db.flightTimes[RouteKey(from, to)]
    flight = { from = from, to = to, start = GetTime(), known = known }
    if not bar then Build() end
    bar:Show()
    Refresh()
    ticker:Show()
end

function ns.FlightLanded()
    if not flight then return end
    local db = DB()
    local took = GetTime() - flight.start
    -- only remember complete, sane trips with a known route
    if db and flight.from and flight.to and took > 5 and took < 1800 then
        db.flightTimes = db.flightTimes or {}
        local key = RouteKey(flight.from, flight.to)
        local old = db.flightTimes[key]
        db.flightTimes[key] = old and math.floor((old + took) / 2 + 0.5) or math.floor(took + 0.5)
    end
    flight = nil
    ticker:Hide()
    if bar and not preview then bar:Hide() end
    if preview then Refresh() end
end

-- Remember which flight the player picked (origin = the node marked CURRENT).
local function OnTakeTaxi(index)
    local okN, num = pcall(NumTaxiNodes)
    local from
    if okN and type(num) == "number" then
        for i = 1, num do
            local okT, kind = pcall(TaxiNodeGetType, i)
            if okT and kind == "CURRENT" then
                local okF, name = pcall(TaxiNodeName, i)
                if okF then from = name end
                break
            end
        end
    end
    local okD, to = pcall(TaxiNodeName, index)
    pending = { from = from, to = okD and to or nil }
end
if hooksecurefunc and TakeTaxiNode then hooksecurefunc("TakeTaxiNode", OnTakeTaxi) end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_CONTROL_LOST")
ev:RegisterEvent("PLAYER_CONTROL_GAINED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event)
    local ok, err = pcall(function()
        if event == "PLAYER_CONTROL_LOST" then
            -- the taxi flag can lag a moment behind losing control
            C_Timer.After(0.3, function() if UnitOnTaxi("player") then StartFlight() end end)
        elseif event == "PLAYER_CONTROL_GAINED" then
            if flight then ns.FlightLanded() end
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- logged in / reloaded mid-flight: show elapsed-only timing from here
            if UnitOnTaxi("player") and not flight then StartFlight() end
        end
    end)
    if not ok and ns.LogError then ns.LogError("flight timer: " .. tostring(err)) end
end)

---------------------------------------------------------------------------
-- Lock / unlock (called by the main addon), reset, toggle
---------------------------------------------------------------------------

function ns.FlightSetLocked(locked)
    if not Enabled() then
        preview = false
        if bar and not flight then bar:Hide() end
        return
    end
    if not bar then Build() end
    preview = not locked
    bar:EnableMouse(not locked)
    if preview then
        bar:Show()
        Refresh()
    elseif not flight then
        bar:Hide()
    end
end

function ns.FlightResetPosition()
    local db = DB()
    if db then db.flightPos = nil end
    if bar then ApplyPosition() end
end

function ns.FlightToggle()
    local db = DB()
    if not db then return end
    db.flightTimer = db.flightTimer == false
    if db.flightTimer then
        if UnitOnTaxi("player") then StartFlight() end
        ns.FlightSetLocked(db.locked)
    else
        flight = nil
        ticker:Hide()
        preview = false
        if bar then bar:Hide(); bar:EnableMouse(false) end
    end
    return db.flightTimer
end
