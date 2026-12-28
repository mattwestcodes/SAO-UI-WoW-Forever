-- SAO Frames: flight timer.
--
-- While you're on a flight path, an SAO-styled bar shows where you're headed, the time
-- left and your progress. Route times come from SAOFlightData.lua (InFlight's Classic
-- Era + WoW Forever times, MIT License); a route missing there is timed on its first
-- flight and remembered. Your own measured times take priority over the built-in ones.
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

-- WoW Forever's "Frequent Flier" Legacy perk makes flight paths 20% faster. Stored
-- times are without it: multiply by this factor for the flight, divide measured times
-- by it before storing. (Same check Blizzard's micro menu uses for the Legacy tree.)
local function SpeedFactor()
    local legacy = Constants and Constants.LegacyConsts
    if not (legacy and legacy.LEGACY_TREE_ADVENTURE_ID and C_Traits) then return 1 end
    local ok, factor = pcall(function()
        local configID = C_Traits.GetConfigIDByTreeID(legacy.LEGACY_TREE_ADVENTURE_ID)
        local node = configID and C_Traits.GetNodeInfo(configID, 110300) -- Frequent Flier
        return (node and node.activeRank and node.activeRank > 0) and (1 / 1.2) or 1
    end)
    return ok and factor or 1
end

-- Base (no speed bonus) seconds for a route: your measured time first, then the data.
local function BaseTime(fromID, toID, fromName, toName)
    local db = DB()
    if fromID and toID then
        local mine = db and db.flightBase and db.flightBase[fromID .. ">" .. toID]
        if mine then return mine end
        local faction = UnitFactionGroup("player")
        local data = ns.FLIGHT_TIMES and ns.FLIGHT_TIMES[faction]
        local t = data and data[fromID] and data[fromID][toID]
        if t then return t end
    end
    -- (older saves were keyed by name, including the speed bonus)
    local byName = db and db.flightTimes and fromName and toName and db.flightTimes[fromName .. " > " .. toName]
    return byName and byName / SpeedFactor() or nil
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
            bar.state:SetText((flight.fromID or flight.from) and "first flight - learning route" or "in flight")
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

-- The flight in progress is also saved (db.flightActive) so a /reload mid-air resumes the
-- countdown instead of starting over as "in flight". Wall-clock time() survives reloads.
local function SaveActive()
    local db = DB()
    if not db then return end
    if not flight then db.flightActive = nil return end
    db.flightActive = { from = flight.from, to = flight.to, fromID = flight.fromID, toID = flight.toID,
        factor = flight.factor, known = flight.known, noRecord = flight.noRecord,
        startEpoch = time() - math.floor(GetTime() - flight.start + 0.5) }
end

-- Resume a saved flight after a reload/relog while still on the taxi. False if none fits.
local function ResumeFlight()
    local db = DB()
    local a = db and db.flightActive
    if flight or not a or not Enabled() or type(a.startEpoch) ~= "number" then return false end
    local elapsed = time() - a.startEpoch
    local limit = (a.known and a.known > 0 and a.known or 1800) + 120
    if elapsed < 0 or elapsed > limit then db.flightActive = nil return false end -- stale
    flight = { from = a.from, to = a.to, fromID = a.fromID, toID = a.toID, factor = a.factor,
               known = a.known, noRecord = a.noRecord, start = GetTime() - elapsed }
    if not bar then Build() end
    bar:Show()
    Refresh()
    ticker:Show()
    return true
end

local function StartFlight(t0)
    if flight or not Enabled() then return end
    local p = pending or {}
    -- a pick at the flight master that never took off (combat, gold, error) must not be
    -- reused for a later gossip/quest flight that skips TakeTaxiNode
    if not p.t or GetTime() - p.t > 10 then p = {} end
    pending = nil
    local base = BaseTime(p.fromID, p.toID, p.from, p.to)
    local factor = SpeedFactor()
    flight = { from = p.from, to = p.to, fromID = p.fromID, toID = p.toID, start = t0 or GetTime(),
               factor = factor, known = base and base * factor or nil }
    SaveActive()
    if not bar then Build() end
    bar:Show()
    Refresh()
    ticker:Show()
end

function ns.FlightLanded()
    if not flight then return end
    local db = DB()
    local took = GetTime() - flight.start
    -- only remember complete, sane trips with a known route (base time, no speed bonus)
    local sane = took > 5 and took < 1800 and not flight.noRecord
    if sane and flight.known and flight.known > 0 then
        local r = took / flight.known -- far off the expected time: interrupted or wrong route
        sane = r > 0.8 and r < 1.5
    end
    if db and sane then
        local base = took / (flight.factor or 1)
        if flight.fromID and flight.toID then
            db.flightBase = db.flightBase or {}
            local key = flight.fromID .. ">" .. flight.toID
            local old = db.flightBase[key]
            db.flightBase[key] = math.floor((old and (old + base) / 2 or base) + 0.5)
        elseif flight.from and flight.to then
            db.flightTimes = db.flightTimes or {}
            db.flightTimes[RouteKey(flight.from, flight.to)] = math.floor(took + 0.5)
        end
    end
    flight = nil
    SaveActive() -- clears db.flightActive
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
    pending = { from = from, to = okD and to or nil, t = GetTime() }
    -- node IDs (what the flight-time data is keyed by), from the open flight map
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
        local okM, mapID = pcall(GetTaxiMapID)
        local okA, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, okM and mapID or nil)
        if okA and type(nodes) == "table" then
            local current = Enum and Enum.FlightPathState and Enum.FlightPathState.Current or 0
            for _, n in ipairs(nodes) do
                if n.slotIndex == index then pending.toID = n.nodeID end
                if n.state == current then pending.fromID = n.nodeID end
            end
        end
    end
end
if hooksecurefunc and TakeTaxiNode then hooksecurefunc("TakeTaxiNode", OnTakeTaxi) end
-- "Request early landing" ends the trip at the next stop: don't learn that as the full route.
if hooksecurefunc and TaxiRequestEarlyLanding then
    hooksecurefunc("TaxiRequestEarlyLanding", function()
        if flight then flight.noRecord = true; SaveActive() end
    end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_CONTROL_LOST")
ev:RegisterEvent("PLAYER_CONTROL_GAINED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, isInitialLogin)
    local ok, err = pcall(function()
        if event == "PLAYER_CONTROL_LOST" then
            -- the taxi flag can lag behind losing control: keep checking for ~2 s, and time
            -- the flight from the moment control was lost
            local t0, tries = GetTime(), 0
            local function check()
                if flight then return end
                if UnitOnTaxi("player") then StartFlight(t0) return end
                tries = tries + 1
                if tries < 10 then C_Timer.After(0.2, check) end
            end
            C_Timer.After(0.1, check)
        elseif event == "PLAYER_CONTROL_GAINED" then
            -- also fires around loading screens mid-flight: only a real landing counts
            -- (the ticker catches landings this misses)
            if flight and not UnitOnTaxi("player") then ns.FlightLanded() end
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- logged in / reloaded mid-flight: resume the saved flight (countdown intact);
            -- with nothing saved, fall back to elapsed-only timing. The taxi flag can lag
            -- behind the loading screen, so look again a moment later.
            local function check(last)
                if flight then return end
                if UnitOnTaxi("player") then
                    if not ResumeFlight() then StartFlight() end
                elseif last then
                    local db = DB()
                    if db then db.flightActive = nil end -- landed (or never flew): drop the leftover
                end
            end
            -- A fresh login can't trust the saved flight: the db is account-wide (could be
            -- another character's) and offline time would skew the countdown and the learned
            -- time. Only a /reload (or zone change) resumes it.
            if isInitialLogin then
                local db = DB()
                if db then db.flightActive = nil end
            end
            check(false)
            C_Timer.After(1.5, function() pcall(check, true) end)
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
        SaveActive() -- timer turned off: forget the saved flight too
        ticker:Hide()
        preview = false
        if bar then bar:Hide(); bar:EnableMouse(false) end
    end
    return db.flightTimer
end
