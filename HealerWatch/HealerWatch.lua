-- HealerWatch: your healer's mana and distance, with a red STOP sign when they
-- are low on mana and/or far away, and a green check when you are good to go.
--
-- Built for WoW Forever (interface 16001), which runs on the modern client.
-- Modern-client note: in combat inside instances, another player's mana and
-- range come back as "secret" values that addon code may not compare or do
-- math on. So the red/green decision is never made in Lua there. Instead the
-- values are handed straight to the game (a step curve for mana, and
-- SetAlphaFromBoolean for range) and the icons are layered so that frame alpha
-- does the logic:
--   green check = (in range) x (mana ok)      -> nested frames multiply alpha
--   red stop    = (mana low) or (out of range) -> two stop signs stacked
-- When the values are readable (out of combat / open world) the addon also
-- does the nicer extras: exact yards, the "wait until X%" latch, and the happy
-- flash when things turn green.
--
-- It also turns red while the healer is drinking, eating or using the Undead
-- racial Cannibalize, since pulling then means they start the fight before
-- they have finished recovering.
--
-- Whenever the sign goes from green to red, or is first seen red, or the
-- healer starts drinking, eating or cannibalizing, red beams flash around the
-- sign for a few seconds with a warning sound. That needs the addon to know
-- the state, so a change in secret mana or range cannot start it; if the
-- sign is red when the values are readable again after a fight, it starts
-- then, after every fight.

local ADDON = ...
local TEX = "Interface\\AddOns\\" .. ADDON .. "\\"

local DEFAULTS = {
    low = 50,      -- mana % below which the stop sign shows
    ready = 80,    -- once low, mana % the healer must get back to before it goes green
    range = 40,    -- yards counted as "far" (only where the game gives exact yards)
    scale = 1,     -- size of the whole window
    sign = 1,      -- size of the sign alone, on top of scale
    locked = false,
    sound = true,
    drink = true,  -- red while the healer is drinking, eating or cannibalizing
    flash = true,  -- flash red for a few seconds when the sign turns red
    point = "CENTER", x = 0, y = 150,
}

local db
local healerUnit
local testState          -- nil | "bad" | "good"
local manaLatched = false -- readable mode: went low, waiting to reach "ready"
local lastGood            -- true / false / nil (nil = unknown, e.g. secret values)
local lastKnownGood       -- like lastGood, but kept through short unknown stretches
local alarmUntil = 0      -- GetTime() at which the red flash ends
local ALARM_SECONDS = 5
local lastDrinking        -- recovering label seen last update, or nil/false
local unknownSince        -- GetTime() when the state became unreadable
-- An unreadable stretch at least this long (a fight) lets the red flash start
-- again afterwards; shorter blips do not, so a flickering value cannot
-- repeat the warning sound.
local UNKNOWN_REARM = 3
local okCurve, lowCurve

local issecret = issecretvalue or function() return false end

--------------------------------------------------------------------------------
-- Frames
--------------------------------------------------------------------------------
local f = CreateFrame("Frame", "HealerWatchFrame", UIParent)
f:SetSize(110, 126)
f:SetFrameStrata("MEDIUM")
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self)
    if not db.locked then self:StartMoving() end
end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint(1)
    db.point, db.x, db.y = point, x, y
end)
f:Hide()

local nameFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
nameFS:SetPoint("TOP", 0, 0)
nameFS:SetWidth(110)
nameFS:SetWordWrap(false)

local iconArea = CreateFrame("Frame", nil, f)
iconArea:SetSize(64, 64)
iconArea:SetPoint("TOP", 0, -14)

local function SetBoolAlpha(region, bool, aTrue, aFalse)
    if region.SetAlphaFromBoolean then
        region:SetAlphaFromBoolean(bool, aTrue, aFalse)
    elseif not issecret(bool) then
        region:SetAlpha(bool and aTrue or aFalse)
    end
end

local function MakeStop(parent)
    local fr = CreateFrame("Frame", nil, parent)
    fr:SetAllPoints(iconArea)
    local t = fr:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints()
    t:SetTexture(TEX .. "stop")  -- the word STOP is drawn into the texture
    return fr
end

-- Red: shown if EITHER layer is visible.
local stopMana = MakeStop(iconArea)   -- alpha 1 when mana is low
local stopRange = MakeStop(iconArea)  -- alpha 1 when out of range

-- Green: outer alpha = in range, inner alpha = mana ok. Both must be 1.
local goodRange = CreateFrame("Frame", nil, iconArea)
goodRange:SetAllPoints(iconArea)
local goodMana = CreateFrame("Frame", nil, goodRange)
goodMana:SetAllPoints(iconArea)

local glow = goodMana:CreateTexture(nil, "BACKGROUND")
glow:SetPoint("CENTER")
glow:SetSize(150, 150)
glow:SetTexture("Interface\\Cooldown\\star4")
glow:SetBlendMode("ADD")
glow:SetVertexColor(0.3, 1, 0.4)
glow:SetAlpha(0)

local check = goodMana:CreateTexture(nil, "ARTWORK")
check:SetAllPoints()
check:SetTexture(TEX .. "check")

-- Happy flash: the glow pulses three times while the check bounces.
local flash = goodMana:CreateAnimationGroup()
do
    local order = 1
    for _ = 1, 3 do
        local a = flash:CreateAnimation("Alpha")
        a:SetTarget(glow); a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.18); a:SetOrder(order)
        local s = flash:CreateAnimation("Scale")
        s:SetTarget(check); s:SetScaleFrom(1, 1); s:SetScaleTo(1.3, 1.3); s:SetDuration(0.18); s:SetOrder(order)
        s:SetSmoothing("OUT")
        order = order + 1
        local a2 = flash:CreateAnimation("Alpha")
        a2:SetTarget(glow); a2:SetFromAlpha(1); a2:SetToAlpha(0); a2:SetDuration(0.22); a2:SetOrder(order)
        local s2 = flash:CreateAnimation("Scale")
        s2:SetTarget(check); s2:SetScaleFrom(1.3, 1.3); s2:SetScaleTo(1, 1); s2:SetDuration(0.22); s2:SetOrder(order)
        s2:SetSmoothing("IN")
        order = order + 1
    end
end

-- Red flash: a big red burst of beams around the sign.
local alarm = CreateFrame("Frame", nil, f)
alarm:SetAllPoints(f)
alarm:Hide()

local alarmGlow = alarm:CreateTexture(nil, "ARTWORK")
alarmGlow:SetPoint("CENTER", iconArea, "CENTER")
alarmGlow:SetSize(200, 200)
alarmGlow:SetTexture("Interface\\Cooldown\\star4")
alarmGlow:SetBlendMode("ADD")
alarmGlow:SetVertexColor(1, 0.1, 0.1)
alarmGlow:SetAlpha(0)

-- Two flashes a second: hard to ignore, and under the three a second at which
-- flashing red becomes a seizure risk.
local alarmAnim = alarm:CreateAnimationGroup()
alarmAnim:SetLooping("REPEAT")
do
    local function pulse(fromA, toA, fromS, toS, order, smoothing)
        local a = alarmAnim:CreateAnimation("Alpha")
        a:SetTarget(alarmGlow); a:SetFromAlpha(fromA); a:SetToAlpha(toA)
        a:SetDuration(0.25); a:SetOrder(order); a:SetSmoothing(smoothing)
        local s = alarmAnim:CreateAnimation("Scale")
        s:SetTarget(alarmGlow); s:SetScaleFrom(fromS, fromS); s:SetScaleTo(toS, toS)
        s:SetDuration(0.25); s:SetOrder(order); s:SetSmoothing(smoothing)
    end
    pulse(0, 1, 0.8, 1.2, 1, "OUT")
    pulse(1, 0, 1.2, 0.8, 2, "IN")
end

local manaFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
manaFS:SetPoint("TOP", iconArea, "BOTTOM", 0, -2)
manaFS:SetTextColor(0.45, 0.75, 1)

-- Distance line: exact yards when readable, otherwise two labels whose alpha
-- the game picks from the (possibly secret) in-range boolean.
local distFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
distFS:SetPoint("TOP", manaFS, "BOTTOM", 0, -1)

local function MakeLabel(text, r, g, b)
    local fr = CreateFrame("Frame", nil, f)
    fr:SetSize(110, 14)
    fr:SetPoint("TOP", manaFS, "BOTTOM", 0, -1)
    local s = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    s:SetPoint("CENTER")
    s:SetText(text)
    s:SetTextColor(r, g, b)
    return fr
end
local inLabel = MakeLabel("In range", 0.3, 1, 0.3)
local outLabel = MakeLabel("TOO FAR", 1, 0.25, 0.25)

local drinkFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
drinkFS:SetPoint("TOP", manaFS, "BOTTOM", 0, -16)
drinkFS:SetTextColor(0.45, 0.75, 1)
drinkFS:Hide()

--------------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------------
-- okAlpha / lowAlpha: 1 or 0 (may be secret). inRange: boolean (may be secret).
-- good: true/false when the addon could work it out itself, nil when it could not.
-- drinking: a label such as "DRINKING" only when the healer is known to be
-- recovering (drinking, eating, cannibalizing); it forces red.
local function Render(name, manaText, okAlpha, lowAlpha, inRange, distText, distFar, good, drinking)
    nameFS:SetText(name)
    manaFS:SetText(manaText)

    if drinking then
        okAlpha, lowAlpha, good = 0, 1, false
        drinkFS:SetText(drinking)
        drinkFS:Show()
    else
        drinkFS:Hide()
    end

    stopMana:SetAlpha(lowAlpha)
    goodMana:SetAlpha(okAlpha)
    SetBoolAlpha(stopRange, inRange, 0, 1)
    SetBoolAlpha(goodRange, inRange, 1, 0)

    if distText then
        distFS:SetText(distText)
        if distFar then distFS:SetTextColor(1, 0.25, 0.25) else distFS:SetTextColor(0.3, 1, 0.3) end
        distFS:Show()
        inLabel:SetAlpha(0)
        outLabel:SetAlpha(0)
    else
        distFS:Hide()
        SetBoolAlpha(inLabel, inRange, 1, 0)
        SetBoolAlpha(outLabel, inRange, 0, 1)
    end

    if good and lastGood == false then
        flash:Stop()
        flash:Play()
        if db.sound and SOUNDKIT and SOUNDKIT.READY_CHECK then
            PlaySound(SOUNDKIT.READY_CHECK, "Master")
        end
    end
    lastGood = good

    -- Red flash: starts when
    --   * it turns red after being green or never known (so a sign that is
    --     already red at login, /reload or with a new healer flashes too);
    --   * it is red after a stretch the addon could not read (a fight in an
    --     instance), so a healer who is still low after each fight sets it
    --     off each time, not only the first;
    --   * the healer starts drinking, eating or cannibalizing, even if the
    --     sign was already red for low mana.
    -- It ends after ALARM_SECONDS or as soon as it is known to be green.
    -- Going unknown mid-flash (a pull right after) lets it run out.
    local now = GetTime()
    if good == nil then
        unknownSince = unknownSince or now
    else
        if unknownSince and now - unknownSince >= UNKNOWN_REARM then
            lastKnownGood = nil
        end
        unknownSince = nil
    end
    local startAlarm = (good == false and lastKnownGood ~= false)
        or (drinking and not lastDrinking)
    lastDrinking = drinking
    if startAlarm then
        alarmUntil = now + ALARM_SECONDS
        if db.flash and db.sound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
            PlaySound(SOUNDKIT.RAID_WARNING, "Master")
        end
    elseif good == true then
        alarmUntil = 0
    end
    if good ~= nil then lastKnownGood = good end
    if db.flash and now < alarmUntil then
        alarm:Show()
        if not alarmAnim:IsPlaying() then alarmAnim:Play() end
    elseif alarm:IsShown() then
        alarmAnim:Stop()
        alarm:Hide()
    end
end

local function BuildCurves()
    if not (C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType) then return end
    local t = math.min(math.max(db.low / 100, 0.01), 0.99)
    okCurve = C_CurveUtil.CreateCurve()
    okCurve:SetType(Enum.LuaCurveType.Step)
    okCurve:AddPoint(0, 0)
    okCurve:AddPoint(t, 1)
    lowCurve = C_CurveUtil.CreateCurve()
    lowCurve:SetType(Enum.LuaCurveType.Step)
    lowCurve:AddPoint(0, 1)
    lowCurve:AddPoint(t, 0)
end

local function ShortName(unit)
    local n = UnitName(unit)
    if issecret(n) then return n end
    if not n then return "Healer" end
    local _, class = UnitClass(unit)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c and c.WrapTextInColorCode then return c:WrapTextInColorCode(n) end
    return n
end

-- Exact yards, only where the game hands them out as plain numbers (open world).
local function ExactYards(unit)
    if not UnitDistanceSquared then return nil end
    local ok, distSq, checked = pcall(UnitDistanceSquared, unit)
    if not ok or issecret(distSq) or issecret(checked) or not checked or not distSq then return nil end
    return math.sqrt(distSq)
end

local MANA = Enum.PowerType.Mana

-- Recovering buffs. Every water's buff is called "Drink" ("Food & Drink" for
-- the combined ones, "Refreshment" for mage tables), every food's is "Food",
-- and the Undead racial is "Cannibalize". The names of spells 430 (Drink),
-- 433 (Food) and 20577 (Cannibalize) give the words in the game's own
-- language. Checked in order, so "Food & Drink" counts as drinking.
local recoverWords
local function SpellName(id)
    local n
    if C_Spell and C_Spell.GetSpellName then
        n = C_Spell.GetSpellName(id)
    elseif GetSpellInfo then
        n = GetSpellInfo(id)
    end
    if type(n) == "string" and n ~= "" then return n end
end

local function RecoverLabel(n)
    if not recoverWords then
        recoverWords = {}
        local function add(word, label)
            if word then recoverWords[#recoverWords + 1] = { word, label } end
        end
        add("Drink", "DRINKING")
        add("Refreshment", "DRINKING")
        add(SpellName(430), "DRINKING")
        add("Food", "EATING")
        add(SpellName(433), "EATING")
        add("Cannibalize", "CANNIBALIZING")
        add(SpellName(20577), "CANNIBALIZING")
    end
    for _, w in ipairs(recoverWords) do
        if n:find(w[1], 1, true) then return w[2] end
    end
end

-- Spell IDs that count, whatever the buff or channel is called.
-- Cannibalize (20577) is a channel; 20578 is its healing effect.
local RECOVER_IDS = { [20577] = "CANNIBALIZING", [20578] = "CANNIBALIZING" }

-- What the healer is channelling, as a label, or nil.
local function ChannelLabel(unit)
    if not UnitChannelInfo then return nil end
    local ok, name, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, unit)
    if not ok then return nil end
    if not issecret(spellID) and spellID and RECOVER_IDS[spellID] then return RECOVER_IDS[spellID] end
    if not issecret(name) and type(name) == "string" then return RecoverLabel(name) end
end

-- One buff: its name and spell ID, nil at the end of the list, or false when
-- the game hides it from addons.
local function Buff(unit, i)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok or issecret(a) then return false end
        if not a then return nil end
        if issecret(a.name) then return false end
        local id = a.spellId
        if issecret(id) then id = nil end
        return a.name, id
    elseif UnitBuff then
        local name, _, _, _, _, _, _, _, _, id = UnitBuff(unit, i)
        if issecret(name) then return false end
        if name == nil then return nil end
        if issecret(id) then id = nil end
        return name, id
    end
    return false
end

-- A label such as "DRINKING", false when not recovering, or nil when the game
-- hides the healer's buffs from addons.
local function RecoverState(unit)
    local label = ChannelLabel(unit)
    if label then return label end
    for i = 1, 40 do
        local name, id = Buff(unit, i)
        if name == nil then return false end
        if name == false then return nil end
        label = (id and RECOVER_IDS[id]) or (type(name) == "string" and RecoverLabel(name))
        if label then return label end
    end
    return false
end

local function Update()
    if testState then
        if testState == "bad" then
            Render("Test Healer", "12%", 0, 1, false, "58 yd", true, false, "DRINKING")
        else
            Render("Test Healer", "100%", 1, 0, true, "9 yd", false, true)
        end
        return
    end

    local unit = healerUnit
    if not unit or not UnitExists(unit) then return end
    local name = ShortName(unit)

    if not UnitIsConnected(unit) then
        Render(name, "OFFLINE", 0, 1, false, "", true, false)
        return
    end
    if UnitIsDeadOrGhost(unit) then
        Render(name, "DEAD", 0, 1, false, "", true, false)
        return
    end

    -- Range ------------------------------------------------------------------
    local inRange, distText, distFar
    local yards = ExactYards(unit)
    if yards then
        inRange = yards <= db.range
        distText = string.format("%.0f yd", yards)
        distFar = not inRange
    else
        local r, checked = UnitInRange(unit)
        if issecret(r) or issecret(checked) then
            inRange = r                       -- secret: the game picks the alpha
        else
            inRange = (checked and r) and true or false
        end
    end

    -- Drinking, eating, cannibalizing -----------------------------------------
    local drinking = db.drink and RecoverState(unit) or nil

    -- Mana -------------------------------------------------------------------
    local pct
    if UnitPowerPercent and CurveConstants and CurveConstants.ScaleTo100 then
        pct = UnitPowerPercent(unit, MANA, false, CurveConstants.ScaleTo100)
    else
        local cur, max = UnitPower(unit, MANA), UnitPowerMax(unit, MANA)
        if issecret(cur) or issecret(max) then
            pct = nil
        else
            pct = (max and max > 0) and (cur / max * 100) or 100
        end
    end

    -- Always test for secret first: no operators may touch a secret value.
    if issecret(pct) then
        -- Secret: let the game compare mana against the threshold.
        manaLatched = false
        local okA, lowA = 1, 0
        if okCurve then
            okA = UnitPowerPercent(unit, MANA, false, okCurve)
            lowA = UnitPowerPercent(unit, MANA, false, lowCurve)
            if type(okA) == "nil" or type(lowA) == "nil" then okA, lowA = 1, 0 end
        end
        Render(name, string.format("%.0f%%", pct), okA, lowA, inRange, distText, distFar, nil, drinking)
    elseif pct ~= nil then
        -- Readable: decide here, with the "stay red until ready%" latch.
        if pct < db.low then
            manaLatched = true
        elseif pct >= math.max(db.ready, db.low) then
            manaLatched = false
        end
        local manaOK = not manaLatched
        -- Low mana is red whatever the range says. Hidden (secret) range counts
        -- as fine: the game shows it on the sign itself, and hides the green
        -- check and its flash while the healer is too far. Only the green
        -- sound can play then, since a sound cannot be hidden that way.
        local good
        if not manaOK then
            good = false
        elseif issecret(inRange) then
            good = true
        else
            good = inRange
        end
        Render(name, string.format("%.0f%%", pct), manaOK and 1 or 0, manaOK and 0 or 1,
            inRange, distText, distFar, good, drinking)
    else
        Render(name, "?", 1, 0, inRange, distText, distFar, nil, drinking)
    end
end

--------------------------------------------------------------------------------
-- Finding the healer
--------------------------------------------------------------------------------
-- Who counts as the healer, in order:
--   1. the player you picked with /hw set
--   2. whoever has the Healer group role
--   3. if nobody has a role (normal on WoW Forever outside the group finder),
--      the only group member of a class that can heal
-- Names and roles can be secret in restricted situations; then "unsure" is
-- returned so the caller keeps whoever it was already watching.
local HEAL_CLASS = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true, MONK = true, EVOKER = true }

local function FindHealer()
    local prefix, count
    if IsInRaid() then
        prefix, count = "raid", GetNumGroupMembers()
    elseif IsInGroup() then
        prefix, count = "party", GetNumSubgroupMembers()
    else
        return nil, false
    end
    local picked, byRole, byClass
    local classCount, unsure = 0, false
    for i = 1, count do
        local u = prefix .. i
        if UnitExists(u) and not UnitIsUnit(u, "player") then
            local name = UnitName(u)
            if issecret(name) then
                unsure = true
            elseif db.pick and name == db.pick then
                picked = picked or u
            end
            local role = UnitGroupRolesAssigned(u)
            if issecret(role) then
                unsure = true
            elseif role == "HEALER" then
                byRole = byRole or u
            end
            local _, class = UnitClass(u)
            if issecret(class) then
                unsure = true
            elseif class and HEAL_CLASS[class] then
                classCount = classCount + 1
                byClass = u
            end
        end
    end
    return picked or byRole or (classCount == 1 and byClass) or nil, unsure
end

local hinted = false
local function Refresh()
    local newUnit, unsure = FindHealer()
    if not newUnit and unsure and healerUnit and UnitExists(healerUnit) then
        newUnit = healerUnit
    end
    if newUnit ~= healerUnit then
        healerUnit = newUnit
        manaLatched = false
        lastGood, lastKnownGood, alarmUntil, lastDrinking, unknownSince = nil, nil, 0, nil, nil
    end
    if not IsInGroup() then
        hinted = false
    elseif not healerUnit and not unsure and not hinted and GetNumGroupMembers() >= 3 then
        hinted = true
        print("|cff33ff66HealerWatch|r: not sure who your healer is. Target them and type |cffffff00/hw set|r.")
    end
    if testState or healerUnit then
        f:Show()
        Update()
    else
        f:Hide()
    end
end

local elapsed = 0
f:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.2 then return end
    elapsed = 0
    Update()
end)

--------------------------------------------------------------------------------
-- Events and slash commands
--------------------------------------------------------------------------------
local function Msg(text)
    print("|cff33ff66HealerWatch|r: " .. text)
end

local function ApplyLayout()
    f:SetScale(db.scale)
    local px = 64 * db.sign
    iconArea:SetSize(px, px)
    glow:SetSize(150 * db.sign, 150 * db.sign)
    alarmGlow:SetSize(200 * db.sign, 200 * db.sign)
    f:SetSize(math.max(110, px), 62 + px)
    f:ClearAllPoints()
    f:SetPoint(db.point, UIParent, db.point, db.x, db.y)
    f:EnableMouse(not db.locked)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_ROLES_ASSIGNED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HealerWatchDB = HealerWatchDB or {}
        db = HealerWatchDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        BuildCurves()
        ApplyLayout()
        Msg("loaded. Type |cffffff00/hw test|r to preview, |cffffff00/hw|r for options.")
        return
    end
    if db then Refresh() end
end)

local testGen = 0
local function StopTest()
    testState = nil
    lastGood, lastKnownGood, alarmUntil, lastDrinking, unknownSince = nil, nil, 0, nil, nil
    Refresh()
end

SLASH_HEALERWATCH1 = "/hw"
SLASH_HEALERWATCH2 = "/healerwatch"
SlashCmdList.HEALERWATCH = function(input)
    local cmd, arg = (input or ""):lower():match("^(%S*)%s*(.-)$")
    local num = tonumber(arg)
    if cmd == "test" then
        if testState then
            StopTest()
            Msg("test ended.")
        else
            Msg("test: red (flashing) for " .. ALARM_SECONDS .. " seconds, then green. Type /hw test again to end.")
            testState = "bad"
            -- Start from unknown, so the red test sign sets off the flash.
            lastGood, lastKnownGood, alarmUntil, lastDrinking, unknownSince = nil, nil, 0, nil, nil
            testGen = testGen + 1
            local gen = testGen
            Refresh()
            C_Timer.After(ALARM_SECONDS, function()
                if testState and gen == testGen then testState = "good"; Update() end
            end)
            C_Timer.After(ALARM_SECONDS + 7, function()
                if testState and gen == testGen then StopTest() end
            end)
        end
    elseif cmd == "set" then
        if UnitExists("target") and UnitIsPlayer("target") and not UnitIsUnit("target", "player")
            and (UnitInParty("target") or UnitInRaid("target")) then
            db.pick = UnitName("target")
            Refresh()
            Msg("watching " .. db.pick .. ".")
        else
            Msg("target a player in your group first, then type /hw set.")
        end
    elseif cmd == "clear" then
        db.pick = nil
        Refresh()
        Msg("back to finding the healer automatically.")
    elseif cmd == "lock" then
        db.locked = true; ApplyLayout(); Msg("locked (clicks pass through).")
    elseif cmd == "unlock" then
        db.locked = false; ApplyLayout(); Msg("unlocked. Drag it where you want it.")
    elseif cmd == "low" and num and num >= 1 and num <= 99 then
        db.low = num; BuildCurves(); Msg("stop sign below " .. num .. "% mana.")
    elseif cmd == "ready" and num and num >= 1 and num <= 100 then
        db.ready = num; Msg("after going low, turns green again at " .. num .. "% mana.")
    elseif cmd == "range" and num and num >= 5 and num <= 100 then
        db.range = num; Msg("far = more than " .. num .. " yards (open world only; dungeons use the game's ~40 yd check).")
    elseif cmd == "scale" and num and num >= 0.5 and num <= 3 then
        db.scale = num; ApplyLayout(); Msg("scale " .. num .. ".")
    elseif cmd == "buffs" then
        local unit = healerUnit
        if not unit or not UnitExists(unit) then
            Msg("no healer found yet.")
        else
            Msg("buffs on " .. UnitName(unit) .. ":")
            for i = 1, 40 do
                local name, id = Buff(unit, i)
                if name == nil then break end
                if name == false then print("  (hidden by the game)"); break end
                print("  " .. name .. " (" .. tostring(id) .. ")" .. ((id and RECOVER_IDS[id] or RecoverLabel(name)) and " - counts" or ""))
            end
            local ok, cname, _, _, _, _, _, _, cid = pcall(UnitChannelInfo or function() end, unit)
            if ok and not issecret(cname) and cname then
                if issecret(cid) then cid = nil end
                print("  channelling: " .. cname .. " (" .. tostring(cid) .. ")"
                    .. ((cid and RECOVER_IDS[cid] or RecoverLabel(cname)) and " - counts" or ""))
            end
        end
    elseif cmd == "sign" and num and num >= 0.5 and num <= 3 then
        db.sign = num; ApplyLayout(); Msg("sign size " .. num .. ".")
    elseif cmd == "drink" then
        db.drink = not db.drink
        Msg("stop sign while the healer drinks, eats or cannibalizes " .. (db.drink and "on." or "off."))
    elseif cmd == "flash" then
        db.flash = not db.flash
        Msg("red flash when the sign turns red " .. (db.flash and "on." or "off."))
    elseif cmd == "sound" then
        db.sound = not db.sound; Msg("sound " .. (db.sound and "on." or "off."))
    elseif cmd == "reset" then
        for k, v in pairs(DEFAULTS) do db[k] = v end
        db.pick = nil
        BuildCurves(); ApplyLayout(); Refresh(); Msg("reset to defaults.")
    else
        Msg("commands:")
        print("  /hw test - preview red then green")
        print("  /hw set - watch your current target (" .. (db.pick or "automatic") .. ")")
        print("  /hw clear - go back to finding the healer automatically")
        print("  /hw lock | unlock - " .. (db.locked and "locked" or "unlocked"))
        print("  /hw low <1-99> - stop sign below this mana % (now " .. db.low .. ")")
        print("  /hw ready <1-100> - mana % to turn green again (now " .. db.ready .. ")")
        print("  /hw range <5-100> - yards that count as far (now " .. db.range .. ")")
        print("  /hw scale <0.5-3> - size of the whole window (now " .. db.scale .. ")")
        print("  /hw sign <0.5-3> - size of the sign only (now " .. db.sign .. ")")
        print("  /hw drink - toggle the stop sign while the healer drinks, eats or cannibalizes (" .. (db.drink and "on" or "off") .. ")")
        print("  /hw flash - toggle the " .. ALARM_SECONDS .. "-second red flash and warning sound when the sign turns red or the healer starts drinking (" .. (db.flash and "on" or "off") .. ")")
        print("  /hw sound - toggle the sounds for red and green (" .. (db.sound and "on" or "off") .. ")")
        print("  /hw reset - defaults")
    end
end
