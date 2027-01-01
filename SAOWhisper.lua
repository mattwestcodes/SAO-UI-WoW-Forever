local ADDON, ns = ...

-- SAO Frames: whisper popup.
--
-- An SAO-styled "MESSAGE" card slides in at the top right when someone whispers you
-- (CHAT_MSG_WHISPER) or sends a Battle.net whisper (CHAT_MSG_BN_WHISPER). Outgoing
-- whispers (CHAT_MSG_*_INFORM) are ignored. No sound of our own: the game's whisper
-- sound plays as usual. One card at a time: a new whisper replaces the content and
-- restarts the timer (so the card always shows the newest tell, which is also the one
-- Blizzard's Reply key answers).
--
-- Reply: clicking the card only dismisses it. Opening the chat edit box from addon code
-- (ChatFrame_SendTell / ChatFrameUtil.OpenChat / SendTell) runs Blizzard's chat code
-- from a tainted call path and taints the edit box's attributes, which can later block
-- protected chat actions ("Interface action failed because of an AddOn"). We can't be
-- sure that's taint-free on 12.x, so the card just tells you the Reply key ("PRESS R TO
-- REPLY", read from your actual REPLY keybinding), which Blizzard handles securely.
--
-- Secret values (12.x): chat args may be secret during restricted encounters. They are
-- never compared, concatenated, truth-tested or measured here; secrets only go straight
-- into FontString:SetText (which accepts them). Truncation to 2 lines is done by the
-- FontString itself (SetMaxLines / fixed height), so we never need the text's length.
--
-- Toggle: db.whisperPopup (default on). Exports ns.WhisperToggle, ns.IsWhisperEnabled,
-- ns.WhisperTest.

local W, H = 300, 74
local POINT, REL, X, Y = "TOPRIGHT", "TOPRIGHT", -40, -260 -- below the minimap cluster
local SLIDE, SHOW, FADE = 0.25, 7, 0.5

local ACCENT_WHISPER = { 0.55, 0.78, 1.00 } -- light blue
local ACCENT_BN      = { 0.00, 0.50, 0.95 } -- Battle.net blue
local ACCENT_GM      = { 0.95, 0.75, 0.20 } -- gold

local function DB()
    local db = ns.GetDB and ns.GetDB()
    if type(db) == "table" then return db end
    if type(SAOFramesDB) == "table" then return SAOFramesDB end
    return nil
end

local function IsSecret(v)
    if ns.IsSecret then return ns.IsSecret(v) end
    return issecretvalue ~= nil and issecretvalue(v) or false
end

local function PlainString(v)
    if IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function IsEnabled()
    local db = DB()
    return not (db and db.whisperPopup == false)
end

local function PlainFont(fs, size)
    pcall(fs.SetFont, fs, STANDARD_TEXT_FONT, size, "")
    if not fs:GetFont() then
        if ns.SetFont then ns.SetFont(fs, size) else fs:SetFont("Fonts\\FRIZQT__.TTF", size, "") end
    end
    fs:SetShadowOffset(0, 0)
end

local function ReplyHint()
    local key = GetBindingKey and GetBindingKey("REPLY")
    if type(key) ~= "string" or key == "" then return "/R TO REPLY" end
    local text = GetBindingText and GetBindingText(key) or key
    if type(text) ~= "string" or text == "" then text = key end
    return "PRESS " .. text:upper() .. " TO REPLY"
end

local card

local function Place(offset)
    card:ClearAllPoints()
    card:SetPoint(POINT, UIParent, REL, X, Y + offset)
end

local function Build()
    card = CreateFrame("Frame", "SAOFrames_WhisperPopup", UIParent)
    card:SetSize(W, H)
    card:SetFrameStrata("HIGH")
    card:SetClampedToScreen(true)
    card:EnableMouse(false)
    Place(0)

    local bg = card:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.92, 0.94, 0.97, 0.96)
    card.top = card:CreateTexture(nil, "BORDER")
    card.top:SetPoint("TOPLEFT"); card.top:SetPoint("TOPRIGHT")
    card.top:SetHeight(3)
    -- class color stripe on the left edge (only when the sender's class is known)
    card.side = card:CreateTexture(nil, "BORDER")
    card.side:SetPoint("TOPLEFT", 0, -3); card.side:SetPoint("BOTTOMLEFT")
    card.side:SetWidth(3)
    card.side:Hide()

    card.head = card:CreateFontString(nil, "OVERLAY")
    PlainFont(card.head, 10)
    card.head:SetTextColor(0.36, 0.4, 0.46)
    card.head:SetPoint("TOPLEFT", 12, -9)

    card.hint = card:CreateFontString(nil, "OVERLAY")
    PlainFont(card.hint, 9)
    card.hint:SetTextColor(0.36, 0.4, 0.46)
    card.hint:SetPoint("TOPRIGHT", -10, -9)
    card.hint:SetPoint("LEFT", card.head, "RIGHT", 8, 0) -- a long key binding gets cut, not overlapped
    card.hint:SetJustifyH("RIGHT")
    card.hint:SetWordWrap(false)

    card.title = card:CreateFontString(nil, "OVERLAY")
    PlainFont(card.title, 14)
    card.title:SetTextColor(0.1, 0.12, 0.15)
    card.title:SetPoint("TOPLEFT", card.head, "BOTTOMLEFT", 0, -3)
    card.title:SetWidth(W - 24)
    card.title:SetJustifyH("LEFT")
    card.title:SetWordWrap(false)

    card.msg = card:CreateFontString(nil, "OVERLAY")
    PlainFont(card.msg, 11)
    card.msg:SetTextColor(0.25, 0.28, 0.33)
    card.msg:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -2)
    card.msg:SetWidth(W - 24)
    card.msg:SetHeight(28) -- 2 lines: longer text is cut with "..."
    card.msg:SetJustifyH("LEFT")
    card.msg:SetJustifyV("TOP")
    card.msg:SetWordWrap(true)
    if card.msg.SetNonSpaceWrap then card.msg:SetNonSpaceWrap(true) end
    if card.msg.SetMaxLines then pcall(card.msg.SetMaxLines, card.msg, 2) end

    -- Slide down + fade in, hold, fade out, then Hide() (never left shown at alpha 0).
    -- Mouse is enabled only while fully visible, so the card can't block clicks while
    -- it is sliding in, fading out, or hidden.
    card:SetScript("OnUpdate", function(self)
        local t = GetTime() - self.shownAt
        if t < SLIDE then
            self:EnableMouse(false)
            self:SetAlpha(math.max(0.05, t / SLIDE))
            Place((SLIDE - t) * 24)
        elseif t < SHOW then
            if self.sliding then self.sliding = false; Place(0) end
            self:SetAlpha(1)
            self:EnableMouse(true)
        elseif t < SHOW + FADE then
            self:EnableMouse(false)
            self:SetAlpha(math.max(0.05, (SHOW + FADE - t) / FADE))
        else
            self:Hide()
        end
    end)
    card:SetScript("OnMouseUp", function(self) self:Hide() end)
    card:SetScript("OnHide", function(self)
        self:EnableMouse(false)
        self:SetAlpha(1)
    end)
    card:Hide()
end

-- Show the card. sender / message / flag / guid may be secret (or nil).
local function Show(kind, sender, message, flag, guid)
    if not card then Build() end

    local accent = kind == "bn" and ACCENT_BN or ACCENT_WHISPER
    local gm = PlainString(flag)
    local isGM = gm == "GM" or gm == "DEV"
    if isGM then accent = ACCENT_GM end
    card.top:SetColorTexture(accent[1], accent[2], accent[3], 1)
    card.head:SetText(isGM and "GAME  MASTER" or (kind == "bn" and "BATTLE.NET  MESSAGE" or "MESSAGE"))
    card.hint:SetText(ReplyHint())

    -- Sender: strip the realm and class-color the stripe only when plain.
    -- (IsSecret is checked first: a secret is never compared, not even to nil)
    if IsSecret(sender) then
        if not pcall(card.title.SetText, card.title, sender) then card.title:SetText("Whisper") end
    else
        local name = PlainString(sender)
        if name and kind ~= "bn" and Ambiguate then
            local ok, short = pcall(Ambiguate, name, "short")
            if ok and PlainString(short) and short ~= "" then name = short end
        end
        if not name or name == "" then name = "Whisper" end
        card.title:SetText(name)
    end

    card.side:Hide()
    local g = PlainString(guid)
    if kind ~= "bn" and g and g ~= "" and GetPlayerInfoByGUID then
        local ok, _, class = pcall(GetPlayerInfoByGUID, g)
        class = ok and PlainString(class) or nil
        local c = class and ((CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class])
            or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
        if c and c.r then
            card.side:SetColorTexture(c.r, c.g, c.b, 1)
            card.side:Show()
        end
    end

    -- Message: plain text is trimmed; a secret goes straight to SetText.
    local text = PlainString(message)
    if text then
        text = text:gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then text = "New message" end
        card.msg:SetText(text)
    elseif IsSecret(message) then
        if not pcall(card.msg.SetText, card.msg, message) then card.msg:SetText("New message") end
    else
        card.msg:SetText("New message")
    end

    card.shownAt = GetTime()
    card.sliding = true
    card:EnableMouse(false)
    card:SetAlpha(0.05)
    Place(SLIDE * 24)
    card:Show()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_WHISPER")
ev:RegisterEvent("CHAT_MSG_BN_WHISPER")
ev:SetScript("OnEvent", function(_, event, message, sender, _, _, _, flag, _, _, _, _, _, guid)
    if not IsEnabled() then return end
    -- honour chat filters (spam / gold-seller blockers): a filtered whisper gets no card.
    -- Only with plain values - a filter could error on hidden ones.
    if not IsSecret(message) and not IsSecret(sender) then
        local getF = (ChatFrameUtil and ChatFrameUtil.GetMessageEventFilters) or ChatFrame_GetMessageEventFilters
        local okF, filters = pcall(getF or function() end, event)
        if okF and type(filters) == "table" then
            for _, filter in ipairs(filters) do
                local okR, blocked = pcall(filter, DEFAULT_CHAT_FRAME, event, message, sender)
                if okR and blocked == true then return end
            end
        end
    end
    local ok, err
    if event == "CHAT_MSG_BN_WHISPER" then
        ok, err = pcall(Show, "bn", sender, message, nil, nil)
    else
        ok, err = pcall(Show, "whisper", sender, message, flag, guid)
    end
    if not ok then
        if card then card:Hide() end
        if ns.LogError then pcall(ns.LogError, "SAOWhisper: " .. tostring(err)) end
    end
end)

function ns.IsWhisperEnabled()
    return IsEnabled()
end

function ns.WhisperToggle()
    local db = DB()
    if not db then
        print("|cff88ccffSAO Frames|r: settings aren't loaded yet, try again in a moment.")
        return
    end
    db.whisperPopup = not IsEnabled()
    if db.whisperPopup then
        print("|cff88ccffSAO Frames|r: whisper popup on.")
    else
        if card then card:Hide() end
        print("|cff88ccffSAO Frames|r: whisper popup off.")
    end
end

function ns.WhisperTest()
    local ok, err = pcall(Show, "whisper", "Thalara", "Want to group up for Scholomance?", nil, nil)
    if not ok then
        if card then card:Hide() end
        print("|cff88ccffSAO Frames|r: whisper popup test failed: " .. tostring(err))
    end
end
