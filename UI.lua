-- Bastion Assignments: the window, its four layouts, the warning text, the
-- minimap button and its menu.

local BA = BastionAssign
local UI = {}
BA.UI = UI

local ROWS, NOTES = 8, 40
local FONT = "Fonts\\FRIZQT__.TTF"
UI.LAYOUTS = {
    { "names",   "Names: icon with seconds, who on top, on whom underneath" },
    { "bars",    "Bars: a draining bar per call (DBM style)" },
    { "icons",   "Icons: big icon with seconds, the call next to it" },
    { "compact", "Small: 16px icon with seconds, then the call" },
}

local function font(fs, size, outline) fs:SetFont(FONT, size, outline and "OUTLINE" or "") end

-- class colour of a raider by name, white for anything else
local function classRGB(name)
    if not name then return 0.92, 0.92, 0.94 end
    local cls
    if name == BA.Me() then cls = select(2, UnitClass("player")) end
    for i = 1, GetNumRaidMembers() do
        local n, _, _, _, _, c = GetRaidRosterInfo(i)
        if n == name then cls = c break end
    end
    local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if c then return c.r, c.g, c.b end
    return 0.92, 0.92, 0.94
end
local function hex(r, g, b) return ("|cff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)) end
UI.ClassRGB = classRGB

local function savePos(f)
    local point, _, _, x, y = f:GetPoint(1)
    BA:DB().pos = { point or "CENTER", x or 0, y or 0 }
end

-- ---------- the note lines' spell tooltips (1 Dec) ----------
-- Hover a line: its first spell's tooltip (yours), and the others it names. Click:
-- keep it open in the tooltip with the close button (the one item links use).
-- Right-click: the next spell on the line (the boss spell is last). Shift-click: link it.
function UI.NoteEnter(b)
    local ids = b.spells
    if not ids or #ids == 0 then return end
    GameTooltip:SetOwner(b, "ANCHOR_LEFT")
    GameTooltip:SetHyperlink("spell:" .. ids[1])
    if #ids > 1 then
        local names = {}
        for k = 2, #ids do names[#names + 1] = "|T" .. BA.SpellIcon(ids[k]) .. ":0|t " .. (BA.SpellName(ids[k]) or "?") end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Also on this line: " .. table.concat(names, ", "), 0.8, 0.8, 0.85, true)
    end
    GameTooltip:AddLine("|cff60ff60Click|r keeps it open (close it with its X).  |cff60ff60Right-click|r: the next spell.", 0.6, 0.6, 0.65, true)
    GameTooltip:Show()
end
function UI.NoteClick(b, button)
    local ids = b.spells
    if not ids or #ids == 0 then return end
    if button == "RightButton" then b.cycle = ((b.cycle or 1) % #ids) + 1 else b.cycle = 1 end
    local id = ids[b.cycle]
    GameTooltip:Hide()
    local link = GetSpellLink and GetSpellLink(id)
    if link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(link) return end
    if SetItemRef then SetItemRef("spell:" .. id, link or "", "LeftButton") end
    UI.pinned = id
end

-- ---------- building ----------
function UI:Build()
    if self.win then return end
    local db = BA:DB()
    local f = CreateFrame("Frame", "BastionAssignWindow", UIParent)
    f:SetSize(260, 40)
    f:SetFrameStrata("MEDIUM")
    if db.pos then f:SetPoint(db.pos[1], UIParent, db.pos[1], db.pos[2], db.pos[3])
    else f:SetPoint("CENTER", UIParent, "CENTER", 330, 60) end
    f:SetMovable(true); f:SetClampedToScreen(true); f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); savePos(s) end)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetTexture(0, 0, 0, 0.55)
    f.edge = f:CreateTexture(nil, "BORDER")
    f.edge:SetTexture(1, 0.82, 0.3, 0.9)
    f.edge:SetHeight(2)
    f.head = f:CreateFontString(nil, "OVERLAY")
    font(f.head, 12, true)
    f.head:SetPoint("TOPLEFT", 4, -4)
    f.head:SetTextColor(1, 0.82, 0.3)
    f.rows = {}
    for i = 1, ROWS do f.rows[i] = self:MakeRow(f) end
    f.notes = {}
    for i = 1, NOTES do
        local n = f:CreateFontString(nil, "OVERLAY")
        font(n, 11, true)
        n:SetJustifyH("LEFT"); n:SetJustifyV("TOP")
        n:SetWidth(280)
        n:Hide()
        f.notes[i] = n
    end
    -- 1 Dec: a see-through button over each note line, for the spell tooltips
    f.noteBtns = {}
    for i = 1, NOTES do
        local b = CreateFrame("Button", nil, f)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetTexture(1, 0.82, 0.3, 0.12)
        b:SetScript("OnEnter", UI.NoteEnter)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetScript("OnClick", UI.NoteClick)
        b:EnableMouse(false)
        b:Hide()
        f.noteBtns[i] = b
    end
    f:Hide()
    self.win = f

    -- the warning: big red text above the middle of the screen
    local w = CreateFrame("Frame", "BastionAssignWarning", UIParent)
    w:SetSize(760, 60); w:SetPoint("CENTER", UIParent, "CENTER", 0, 170)
    w:SetFrameStrata("HIGH")
    w.text = w:CreateFontString(nil, "OVERLAY")
    font(w.text, 24, true)
    w.text:SetPoint("CENTER")
    w.text:SetWidth(760)   -- long lines wrap instead of running off the screen
    w.text:SetTextColor(1, 0.2, 0.2)
    -- 1 Dec: a minimize button, for raiders whose raid frames sit under the warning (Lady's
    -- "DECURSE ON X" / "CYCLONE X" lines): small text and icon, remembered (BastionDB.smallWarn)
    local mb = CreateFrame("Button", nil, w)
    mb:SetSize(18, 18)
    mb.bg = mb:CreateTexture(nil, "BACKGROUND"); mb.bg:SetAllPoints(); mb.bg:SetTexture(0, 0, 0, 0.6)
    mb.t = mb:CreateFontString(nil, "OVERLAY"); font(mb.t, 14, true); mb.t:SetPoint("CENTER", 0, 1)
    mb:SetScript("OnClick", function()
        local db = BA:DB()
        db.smallWarn = not db.smallWarn
        UI:SizeWarning()
    end)
    mb:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(BA:DB().smallWarn and "Make the warnings big again" or "Make the warnings small (your raid frames stay visible)")
        GameTooltip:Show()
    end)
    mb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    w.mini = mb
    w:Hide()
    self.warn = w
    self:SizeWarning()

    -- the escape warning: your way out, its icon beating like a heart, the reason under it
    local e = CreateFrame("Frame", "BastionAssignEscape", UIParent)
    e:SetSize(400, 150); e:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    e:SetFrameStrata("HIGH")
    e.icon = e:CreateTexture(nil, "ARTWORK"); e.icon:SetPoint("TOP", 0, 0); e.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- the arrow (points up = straight ahead; turned with SetTexCoord, 3.3.5 has no SetRotation)
    e.arrow = e:CreateTexture(nil, "ARTWORK"); e.arrow:SetSize(72, 72); e.arrow:SetPoint("TOP", 0, 4)
    e.arrow:SetTexture("Interface\\Minimap\\MinimapArrow"); e.arrow:SetVertexColor(1, 0.82, 0.25)
    e.arrow:Hide()
    e.how = e:CreateFontString(nil, "OVERLAY"); font(e.how, 22, true); e.how:SetPoint("TOP", e.icon, "BOTTOM", 0, -6)
    e.how:SetTextColor(0.4, 1, 0.4)
    e.text = e:CreateFontString(nil, "OVERLAY"); font(e.text, 18, true); e.text:SetPoint("TOP", e.how, "BOTTOM", 0, -4)
    e.text:SetWidth(700); e.text:SetTextColor(1, 0.25, 0.25)
    e:Hide()
    e:SetScript("OnUpdate", function(f)
        local x = BA.esc
        local now = GetTime()
        -- a debuff warning stays while you have the debuff (and goes when it is dropped);
        -- the others stay their few seconds
        local still
        if x and x.aura then still = (UnitDebuff("player", x.aura) and now < x.untilT + 10) or now < (x.start or 0) + 1.5
        else still = x and now < x.untilT end
        if not still then f:Hide(); BA.esc = nil; return end
        -- heartbeat: two quick beats a second
        local ph = (now * 1.6) % 1
        local beat = (ph < 0.12 and ph / 0.12) or (ph < 0.24 and (0.24 - ph) / 0.12) or (ph > 0.3 and ph < 0.4 and (ph - 0.3) / 0.1 * 0.6)
                     or (ph >= 0.4 and ph < 0.5 and (0.5 - ph) / 0.1 * 0.6) or 0
        if x.npc and (f.npcAcc or 0) < now then          -- the green ooze: re-check how close, 4 times a second
            f.npcAcc = now + 0.25
            f.text:SetText(BA:DropText(x))
        end
        local size = (x.small and 36 or 64) * (1 + 0.28 * beat)
        f.icon:SetSize(size, size)
        f.icon:SetAlpha(0.75 + 0.25 * beat)
        if x.arrowTo or x.arrowXY then
            local a, yards
            if x.arrowXY then
                -- a spot on the map: the yards left under the arrow, green "IN PLACE" when there
                a, yards = BA:PointAngle(x.arrowXY[1], x.arrowXY[2])
                -- a path (Swarming Shadows: the wall, then round it): on to the next point when there
                if x.path and yards and yards <= BA.SPOT_NEAR and (x.pathI or 1) < #x.path then
                    x.pathI = (x.pathI or 1) + 1
                    x.arrowXY = x.path[x.pathI]
                    a, yards = BA:PointAngle(x.arrowXY[1], x.arrowXY[2])
                end
                if yards then
                    local step = x.path and #x.path > 1 and ("POINT %d: "):format(x.pathI or 1) or ""
                    local base = x.howBase and (x.howBase .. "   ") or ""
                    if yards <= BA.SPOT_NEAR then f.how:SetText(base .. "|cff60ff60IN PLACE|r"); a = nil
                    else f.how:SetText(base .. step .. ("%d YARDS"):format(math.floor(yards + 0.5))) end
                end
            else
                a = BA:ArrowAngle(x.arrowTo)
            end
            if a then
                local s, c = math.sin(a), math.cos(a)
                -- which part of the texture each screen corner shows, so the arrow
                -- appears turned counter-clockwise by a (texture y grows downwards)
                local function p(px, py)
                    px, py = px - 0.5, py - 0.5
                    return 0.5 + px * c - py * s, 0.5 + px * s + py * c
                end
                local ulx, uly = p(0, 0); local llx, lly = p(0, 1); local urx, ury = p(1, 0); local lrx, lry = p(1, 1)
                f.arrow:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
                f.arrow:SetSize(72 * (1 + 0.15 * beat), 72 * (1 + 0.15 * beat))
                f.arrow:Show()
            else
                f.arrow:Hide()
            end
        end
    end)
    self.esc = e

    self:BuildMinimap()
end

-- ---------- the partner tracker (Lady: druid + shadow priest) ----------
-- In the fight (and in the 10 minutes after the plan arrives, to get in place):
-- an arrow to your partner, their name, green when you stand together (about 10
-- yards, CheckInteractDistance 3), red when you do not.
local function unitByName(name)
    for i = 1, GetNumRaidMembers() do if UnitName("raid" .. i) == name then return "raid" .. i end end
    for i = 1, GetNumPartyMembers() do if UnitName("party" .. i) == name then return "party" .. i end end
end
function UI.TurnArrow(tex, a)
    local s, c = math.sin(a), math.cos(a)
    local function p(px, py)
        px, py = px - 0.5, py - 0.5
        return 0.5 + px * c - py * s, 0.5 + px * s + py * c
    end
    local ulx, uly = p(0, 0); local llx, lly = p(0, 1); local urx, ury = p(1, 0); local lrx, lry = p(1, 1)
    tex:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
end
function UI:BuildBuddy()
    if self.buddy then return self.buddy end
    local db = BA:DB()
    local f = CreateFrame("Frame", "BastionBuddy", UIParent)
    f:SetSize(210, 40)
    if db.buddyPos then f:SetPoint(db.buddyPos[1], UIParent, db.buddyPos[1], db.buddyPos[2], db.buddyPos[3])
    else f:SetPoint("CENTER", UIParent, "CENTER", 0, -170) end
    f:SetMovable(true); f:SetClampedToScreen(true); f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); local pt, _, _, x, y = s:GetPoint(1); BA:DB().buddyPos = { pt or "CENTER", x or 0, y or 0 } end)
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetTexture(0, 0, 0, 0.55)
    f.arrow = f:CreateTexture(nil, "ARTWORK"); f.arrow:SetSize(34, 34); f.arrow:SetPoint("LEFT", 3, 0)
    f.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    f.ok = f:CreateTexture(nil, "ARTWORK"); f.ok:SetSize(26, 26); f.ok:SetPoint("LEFT", 7, 0)
    f.ok:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    f.top = f:CreateFontString(nil, "OVERLAY"); font(f.top, 12, true); f.top:SetPoint("TOPLEFT", 42, -5)
    f.bottom = f:CreateFontString(nil, "OVERLAY"); font(f.bottom, 10, true); f.bottom:SetPoint("BOTTOMLEFT", 42, 5)
    f:Hide()
    self.buddy = f
    return f
end
function UI:UpdateBuddy(now)
    local mates, cid = BA:MyBuddies()
    local f = self.buddy
    if not mates then
        -- Lana'thel: stack on the leader's player within 3.5 yards (same little window)
        local name, u, yards = BA:StackOn(now or GetTime())
        if not name then if f then f:Hide() end return end
        f = self:BuildBuddy()
        f.top:SetText("Stack on " .. name)
        if yards and yards <= BA.STACK_YARDS then
            f.bottom:SetText("|cff60ff60stacked|r")
            f.arrow:Hide(); f.ok:Show()
            f.bg:SetTexture(0, 0.25, 0.05, 0.55)
        else
            f.ok:Hide()
            f.bottom:SetText(yards and ("|cffff5050%.1f yards: move in|r"):format(yards) or "|cffff5050move in|r")
            f.bg:SetTexture(0.3, 0, 0, 0.55)
            local a = BA:ArrowAngle(u)
            if a then UI.TurnArrow(f.arrow, a); f.arrow:SetVertexColor(1, 0.35, 0.35); f.arrow:Show() else f.arrow:Hide() end
        end
        f:Show()
        return
    end
    local plan = BA:DB().plans[cid]
    local fighting = UnitAffectingCombat("player")
    local fresh = plan and plan.at and (time() - plan.at) < 600
    if not (fighting or fresh or self.unlocked) then if f then f:Hide() end return end
    f = self:BuildBuddy()
    local far, close = {}, {}
    for _, n in ipairs(mates) do
        local u = unitByName(n)
        if u and CheckInteractDistance(u, 3) then close[#close + 1] = n else far[#far + 1] = { n, u } end
    end
    f.top:SetText("Your partner: " .. table.concat(mates, ", "))
    if #far == 0 then
        f.bottom:SetText("|cff60ff60together|r")
        f.arrow:Hide(); f.ok:Show()
        f.bg:SetTexture(0, 0.25, 0.05, 0.55)
    else
        f.ok:Hide()
        f.bottom:SetText("|cffff5050move next to " .. far[1][1] .. "|r")
        f.bg:SetTexture(0.3, 0, 0, 0.55)
        local a = far[1][2] and BA:ArrowAngle(far[1][2])
        if a then UI.TurnArrow(f.arrow, a); f.arrow:SetVertexColor(1, 0.35, 0.35); f.arrow:Show() else f.arrow:Hide() end
    end
    f:Show()
end

-- ---------- HoP: the words, the HoP icon beating, and the raider's Grid2 frame pulsing gold ----------
-- WoW does not let an addon target or cast on someone in combat; Grid2's frames
-- are click frames Blizzard allows, so the right one pulses and you click it.
local function grid2FrameFor(unit)
    if not (Grid2Frame and Grid2Frame.registeredFrames) then return nil end
    for _, fr in pairs(Grid2Frame.registeredFrames) do
        if fr.unit and fr:IsVisible() and UnitIsUnit(fr.unit, unit) then return fr end
    end
end
UI.Grid2FrameFor = grid2FrameFor
function UI:ShowHop(name, unit, words, kind)
    local h = self.hop
    if not name then
        if h then h:Hide(); if h.glow then h.glow:Hide() end end
        self.hopName = nil
        return
    end
    if not h then
        h = CreateFrame("Frame", "BastionHop", UIParent)
        h:SetSize(600, 110); h:SetPoint("CENTER", UIParent, "CENTER", 0, 120); h:SetFrameStrata("HIGH")
        h.icon = h:CreateTexture(nil, "ARTWORK"); h.icon:SetPoint("TOP"); h.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local _, _, tex = GetSpellInfo(10278)
        h.icon:SetTexture(tex or "Interface\\Icons\\Spell_Holy_SealOfProtection")
        h.text = h:CreateFontString(nil, "OVERLAY"); font(h.text, 22, true); h.text:SetPoint("TOP", h.icon, "BOTTOM", 0, -6)
        h.text:SetTextColor(1, 0.85, 0.3)
        h.sub = h:CreateFontString(nil, "OVERLAY"); font(h.sub, 11, true); h.sub:SetPoint("TOP", h.text, "BOTTOM", 0, -3)
        h.sub:SetTextColor(0.85, 0.85, 0.9)
        -- the gold frame put over the raider's Grid2 frame (ours, not Grid2's: no taint)
        h.glow = CreateFrame("Frame", nil, UIParent)
        h.glow:SetFrameStrata("HIGH")
        local function edge(p1, p2, w, ht)
            local t = h.glow:CreateTexture(nil, "OVERLAY"); t:SetTexture(1, 0.82, 0.2, 1)
            t:SetPoint(p1); t:SetPoint(p2)
            if w then t:SetWidth(w) else t:SetHeight(ht) end
        end
        edge("TOPLEFT", "TOPRIGHT", nil, 3); edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 3)
        edge("TOPLEFT", "BOTTOMLEFT", 3); edge("TOPRIGHT", "BOTTOMRIGHT", 3)
        h.glow.fill = h.glow:CreateTexture(nil, "ARTWORK"); h.glow.fill:SetAllPoints(); h.glow.fill:SetTexture(1, 0.82, 0.2, 0.25)
        h.glow:Hide()
        h:SetScript("OnUpdate", function(s)
            local ph = (GetTime() * 1.6) % 1
            local beat = (ph < 0.12 and ph / 0.12) or (ph < 0.24 and (0.24 - ph) / 0.12) or 0
            local sz = 56 * (1 + 0.28 * beat)
            s.icon:SetSize(sz, sz)
            if s.glow:IsShown() then s.glow:SetAlpha(0.45 + 0.55 * beat) end
        end)
        self.hop = h
    end
    local K = BA.SQUARE_KINDS[kind or "hop"] or BA.SQUARE_KINDS.hop
    local _, _, ktex = GetSpellInfo(K.spell)
    if ktex then h.icon:SetTexture(ktex) end
    if self.hopName ~= name then
        self.hopName = name
        PlaySound("RaidWarning")
    end
    h.text:SetText(words)
    local gf = grid2FrameFor(unit)
    if gf then
        h.glow:ClearAllPoints(); h.glow:SetAllPoints(gf); h.glow:Show()
        h.sub:SetText("click their beating square, or " .. name .. "'s frame (it pulses gold) then " .. K.name)
    else
        h.glow:Hide()
        h.sub:SetText("click their beating square, or target " .. name .. " then " .. K.name)
    end
    h:Show()
end

function UI:SizeWarning()
    local w = self.warn
    if not w then return end
    local small = BA:DB().smallWarn
    font(w.text, small and 13 or 24, true)
    w.text:SetWidth(small and 420 or 760)
    w:SetHeight(small and 30 or 60)
    w.mini.t:SetText(small and "+" or "-")
end

function UI:ShowEscape(x)
    local e = self.esc
    if not e then return end
    if x.arrowTo or x.arrowXY then e.icon:Hide() else e.icon:Show(); e.arrow:Hide() end
    e.icon:SetTexture(x.tex or "Interface\\Icons\\INV_Misc_QuestionMark")
    -- "soon" calls (Malleable Goo / Choking Gas in 2 seconds) are the small kind
    e.icon:SetSize(x.small and 36 or 64, x.small and 36 or 64)
    font(e.text, x.small and 14 or 18, true)
    e.how:SetText(x.how or "")
    e.text:SetText(x.text or "")
    e:Show()
end

-- One row holds the pieces of all four layouts; Update shows the right ones.
function UI:MakeRow(f)
    local r = CreateFrame("Frame", nil, f)
    r:SetSize(260, 26)
    r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(); r.hl:SetTexture(1, 0.82, 0.2, 0.18)
    -- names / icons: one icon with the seconds on it, two lines of text
    r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetPoint("LEFT", 0, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.eta = r:CreateFontString(nil, "OVERLAY"); r.eta:SetPoint("CENTER", r.icon, "CENTER", 0, 0)
    r.top = r:CreateFontString(nil, "OVERLAY"); r.top:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 5, -1); r.top:SetJustifyH("LEFT")
    r.bottom = r:CreateFontString(nil, "OVERLAY"); r.bottom:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 5, 1); r.bottom:SetJustifyH("LEFT")
    -- bars
    r.bBack = r:CreateTexture(nil, "BACKGROUND"); r.bBack:SetTexture(0, 0, 0, 0.55)
    r.bFill = r:CreateTexture(nil, "BORDER"); r.bFill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    r.bText = r:CreateFontString(nil, "OVERLAY"); r.bText:SetJustifyH("LEFT"); font(r.bText, 11, true)
    r.bTime = r:CreateFontString(nil, "OVERLAY"); font(r.bTime, 12, true)
    -- small
    r.line = r:CreateFontString(nil, "OVERLAY"); r.line:SetJustifyH("LEFT"); font(r.line, 11, true)
    r:Hide()
    return r
end

local function hideParts(r)
    r.icon:Hide(); r.eta:Hide(); r.top:Hide(); r.bottom:Hide()
    r.bBack:Hide(); r.bFill:Hide(); r.bText:Hide(); r.bTime:Hide(); r.line:Hide()
end

-- seconds as the layouts write them: 12, 7.9, 1.5 (red), GO
local function secs(left, decimals)
    if left <= 0 then return "|cff60ff60GO|r" end
    if left <= 3 then return ("|cffff5050%.1f|r"):format(left) end
    if decimals and left < 10 then return ("%.1f"):format(left) end
    if left >= 100 then return math.floor(left / 60) .. "m" end
    return tostring(math.ceil(left))
end

-- Pretend rows for moving the window with nothing to show.
local function previewCues(now)
    return {
        { key = "pv1", at = now + 7.9, window = 8, spell = 31821, aura = 48943, h = "AM", l = "Infest #1", x = "Aura Mastery (Shadow Resistance Aura)" },
        { key = "pv2", at = now + 4.4, window = 8, spell = 10278, h = "HoP", g = "Tankname", l = "Ooze #1", x = "Hand of Protection on Tankname" },
        { key = "pv3", at = now + 15, window = 8, spell = 32182, h = "Hero", q = "Ranged DPS", l = "Pull", x = "stand in the centre" },
    }
end

-- ---------- drawing ----------
function UI:Update(cues, now)
    local f = self.win
    if not f then return end
    local db = BA:DB()
    -- the warning
    if BA.warnIcon and BA.warnText then
        -- a warning with an icon (Blood Nova spread): the icon beats left of the words
        if not self.warn.icon then
            self.warn.icon = self.warn:CreateTexture(nil, "ARTWORK")
            self.warn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        local ph = (now * 1.6) % 1
        local beat = (ph < 0.15) and (ph / 0.15) or (ph < 0.3 and (0.3 - ph) / 0.15) or 0
        local sz = (db.smallWarn and 22 or 44) * (1 + 0.25 * beat)
        self.warn.icon:SetSize(sz, sz)
        self.warn.icon:ClearAllPoints(); self.warn.icon:SetPoint("BOTTOM", self.warn.text, "TOP", 0, 6)
        self.warn.icon:SetTexture(BA.warnIcon); self.warn.icon:Show()
    elseif self.warn.icon then
        self.warn.icon:Hide()
    end
    if BA.warnText then
        self.warn.text:SetText(BA.warnText)
        local a = 0.65 + 0.35 * math.abs(math.sin(now * 5))
        self.warn.text:SetAlpha(a)
        -- the minimize button sits just left of the words
        local sw, fw = tonumber(self.warn.text:GetStringWidth()) or 0, tonumber(self.warn.text:GetWidth()) or 760
        local half = math.min(sw, fw) / 2
        self.warn.mini:ClearAllPoints(); self.warn.mini:SetPoint("RIGHT", self.warn, "CENTER", -half - 8, 0)
        self.warn:Show()
        if not self.warnSound or now - self.warnSound > 3 then
            self.warnSound = now
            PlaySound("RaidWarning")
        end
    else
        self.warn:Hide()
    end

    local preview = false
    if #cues == 0 and self.unlocked then cues, preview = previewCues(now), true end
    local inCombat = UnitAffectingCombat("player")
    local cid = BA:CurrentBoss()
    local notes, noteSpells = {}, {}
    if db.showNotes and cid and (not inCombat or db.notesInCombat or self.unlocked) then
        for _, sec in ipairs(BA:Sections(cid)) do
            notes[#notes + 1] = "|cffffd25a" .. sec.title .. "|r"
            for i, l in ipairs(sec.lines) do
                notes[#notes + 1] = "  " .. l
                noteSpells[#notes] = sec.spells and sec.spells[i]
            end
        end
    end
    if #cues == 0 and #notes == 0 and not self.unlocked then f:Hide() return end

    f:SetScale(db.scale or 1)
    f:Show()
    local plan = cid and db.plans[cid]
    local head
    if self.unlocked then head = "Drag me. Minimap button: click again to lock."
    elseif #cues > 0 then
        local c = cues[1]
        head = (BA:BossName(c.cid or cid)) .. ((c.l and c.l ~= "") and ("  |cff9a9aa0" .. c.l .. "|r") or "")
    else
        head = BA:BossName(cid) .. (plan and plan.from and ("  |cff9a9aa0from " .. plan.from .. "|r") or "")
    end
    f.head:SetText(head)

    local layout = db.layout or "names"
    local y = -20
    local width = 200
    for i, r in ipairs(f.rows) do
        local c = cues[i]
        if c then
            hideParts(r)
            r:ClearAllPoints()
            local left = c.at - now
            local icon = BA.SpellIcon(c.spell)
            if not c.spell or c.spell == 0 then
                -- 1 Dec: no spell of yours on this call: the boss spell it answers ("Slime Spray #2")
                local h = BA.SpellsIn(c.l)[1] or BA.SpellsIn(c.x)[1]
                if h then icon = h.tex end
            end
            local who = c.q or BA.Me()
            local wr, wg, wb = 1, 0.82, 0.35
            if not c.q then wr, wg, wb = classRGB(BA.Me()) end
            local what = c.x or c.h or "?"
            if layout == "names" then
                r:SetSize(190, 26); r:SetPoint("TOPLEFT", 2, y); y = y - 30
                r.icon:SetSize(26, 26); r.icon:SetTexture(icon); r.icon:Show()
                font(r.eta, 12, true); r.eta:SetText(secs(left, true)); r.eta:Show()
                font(r.top, 12, true); r.top:SetText(hex(wr, wg, wb) .. who .. "|r"); r.top:Show()
                font(r.bottom, 11, true)
                if c.g then r.bottom:SetText(hex(classRGB(c.g)) .. c.g .. "|r")
                else r.bottom:SetText("|cffd8d8e0" .. (c.h or what) .. "|r") end
                r.bottom:Show()
                width = math.max(width, 190)
            elseif layout == "bars" then
                r:SetSize(262, 20); r:SetPoint("TOPLEFT", 2, y); y = y - 23
                r.icon:SetSize(20, 20); r.icon:SetTexture(icon); r.icon:Show()
                r.bBack:ClearAllPoints(); r.bBack:SetPoint("LEFT", r.icon, "RIGHT", 1, 0); r.bBack:SetSize(240, 20); r.bBack:Show()
                local frac = math.max(0.02, math.min(1, left / (c.window or 8)))
                if left <= 0 then frac = 1 end
                r.bFill:ClearAllPoints(); r.bFill:SetPoint("TOPLEFT", r.bBack, "TOPLEFT"); r.bFill:SetSize(240 * frac, 20)
                if left <= 0 then r.bFill:SetVertexColor(0.2, 0.85, 0.3) else r.bFill:SetVertexColor(wr, wg, wb) end
                r.bFill:Show()
                r.bText:ClearAllPoints(); r.bText:SetPoint("LEFT", r.bBack, "LEFT", 4, 0); r.bText:SetWidth(196)
                r.bText:SetText((c.q and (c.q .. ": ") or "") .. what); r.bText:Show()
                r.bTime:ClearAllPoints(); r.bTime:SetPoint("RIGHT", r.bBack, "RIGHT", -4, 0)
                r.bTime:SetText(secs(left, true)); r.bTime:Show()
                width = math.max(width, 264)
            elseif layout == "icons" then
                r:SetSize(280, 30); r:SetPoint("TOPLEFT", 2, y); y = y - 34
                r.icon:SetSize(30, 30); r.icon:SetTexture(icon); r.icon:Show()
                font(r.eta, 15, true); r.eta:SetText(secs(left, false)); r.eta:Show()
                font(r.top, 12, true); r.top:SetText(hex(wr, wg, wb) .. (c.q and (c.q .. ": ") or "") .. "|r" .. what); r.top:SetWidth(240); r.top:Show()
                font(r.bottom, 10, false); r.bottom:SetText("|cff9a9aa0" .. (c.l or "") .. "|r"); r.bottom:Show()
                width = math.max(width, 280)
            else -- compact
                r:SetSize(240, 17); r:SetPoint("TOPLEFT", 2, y); y = y - 18
                r.icon:SetSize(16, 16); r.icon:SetTexture(icon); r.icon:Show()
                font(r.eta, 10, true); r.eta:SetText(secs(left, false)); r.eta:Show()
                r.line:ClearAllPoints(); r.line:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
                local short = c.h or what
                if c.g then short = short .. " > " .. hex(classRGB(c.g)) .. c.g .. "|r" end
                if c.q then short = hex(1, 0.82, 0.35) .. c.q .. ":|r " .. short end
                r.line:SetText(short .. "  |cff9a9aa0" .. (c.l or "") .. "|r"); r.line:Show()
                width = math.max(width, 240)
            end
            if preview then r:SetAlpha(0.6) else r:SetAlpha(1) end
            if left <= 3 and not preview then r.hl:Show() else r.hl:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    -- the notes under the calls
    if #cues > 0 and #notes > 0 then y = y - 4 end
    for i, n in ipairs(f.notes) do
        local t = notes[i]
        local b = f.noteBtns and f.noteBtns[i]
        if t then
            n:ClearAllPoints(); n:SetPoint("TOPLEFT", 4, y)
            -- 1 Dec: each spell the line names gets its icon in front of it
            n:SetText(BA.Iconize(t)); n:Show()
            local h = math.max(13, n:GetStringHeight() + 2)
            if b then
                -- hover: the spell's tooltip; click: keep it open (it has a close button).
                -- Only out of combat: in a fight the window must never catch a click.
                local sp = noteSpells[i]
                b.spells = sp
                b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", 2, y + 1); b:SetSize(284, h)
                if sp and #sp > 0 and not inCombat then b:EnableMouse(true); b:Show() else b:EnableMouse(false); b:Hide() end
            end
            y = y - h
            width = math.max(width, 288)
        else
            n:Hide()
            if b then b:EnableMouse(false); b:Hide() end
        end
    end
    if #notes > NOTES then
        f.notes[NOTES]:SetText("|cff9a9aa0... more: /ba plan prints them all|r")
    end
    f:SetSize(width + 4, -y + 4)
    f.bg:ClearAllPoints(); f.bg:SetAllPoints()
    f.edge:ClearAllPoints(); f.edge:SetPoint("TOPLEFT"); f.edge:SetPoint("TOPRIGHT")
    if self.unlocked then f.edge:Show() else f.edge:Hide() end
end

function UI:Refresh() if BA.ticker then BA.ticker.acc = 1 end end

function UI:SetUnlocked(on)
    self.unlocked = on and true or false
    if self.win then self.win:EnableMouse(self.unlocked) end
    if self.unlocked then BA:Print("Drag the window where you want it, then click the minimap button again to lock it.") end
    self:Refresh()
end

-- ---------- the minimap button ----------
local atan2 = math.atan2 or math.atan
function UI:PlaceMinimap()
    local b = self.mm
    if not b then return end
    local a = math.rad(BA:DB().mm.angle or 215)
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * 80, math.sin(a) * 80)
    if BA:DB().mm.hide then b:Hide() else b:Show() end
end

function UI:BuildMinimap()
    local b = CreateFrame("Button", "BastionAssignMinimapButton", Minimap)
    b:SetSize(31, 31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20); icon:SetPoint("TOPLEFT", 6, -5)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(s)
        s:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local sc = Minimap:GetEffectiveScale()
            BA:DB().mm.angle = math.deg(atan2(py / sc - my, px / sc - mx))
            UI:PlaceMinimap()
        end)
    end)
    b:SetScript("OnDragStop", function(s) s:SetScript("OnUpdate", nil) end)
    -- 30 Nov: "when i click on it a menu, i dont like the right click select": both clicks open the panel
    b:SetScript("OnClick", function() UI:TogglePanel() end)
    b:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cffffd25aBastion|r")
        local cid = BA:CurrentBoss()
        local plan = cid and BA:DB().plans[cid]
        if plan then GameTooltip:AddLine(("%s: %d lines for you (from %s)"):format(BA:BossName(cid), #BA:MyRules(cid), plan.from or "?"), 0.85, 0.85, 0.9)
        else GameTooltip:AddLine("No plan yet: the raid leader pushes it before the pull.", 0.85, 0.85, 0.9, true) end
        local sr = 0
        for _ in pairs((BA.Roll and BA.Roll:Board().players) or {}) do sr = sr + 1 end
        if sr > 0 then GameTooltip:AddLine(("Soft reserves: %d players"):format(sr), 0.85, 0.85, 0.9) end
        GameTooltip:AddLine("Click: open Bastion (plan, soft reserve, settings)", 0.6, 0.8, 1)
        GameTooltip:AddLine("Drag: move this button", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.mm = b
    self:PlaceMinimap()
end

function UI:OpenMenu(anchor)
    local db = BA:DB()
    if not self.menu then self.menu = CreateFrame("Frame", "BastionAssignMenu", UIParent, "UIDropDownMenuTemplate") end
    local list = {
        { text = "Bastion Assignments", isTitle = true, notCheckable = true },
        { text = "Layout", isTitle = true, notCheckable = true },
    }
    for _, l in ipairs(self.LAYOUTS) do
        list[#list + 1] = { text = l[2], checked = (db.layout == l[1]), func = function() db.layout = l[1]; UI:Refresh() end }
    end
    list[#list + 1] = { text = "Size", isTitle = true, notCheckable = true }
    for _, sc in ipairs({ 0.8, 1, 1.2, 1.5 }) do
        list[#list + 1] = { text = math.floor(sc * 100 + 0.5) .. "%", checked = (math.abs((db.scale or 1) - sc) < 0.01),
            func = function() db.scale = sc; UI:Refresh() end }
    end
    list[#list + 1] = { text = "Options", isTitle = true, notCheckable = true }
    list[#list + 1] = { text = "Show my notes before the pull", checked = db.showNotes, keepShownOnClick = true,
        func = function() db.showNotes = not db.showNotes; UI:Refresh() end }
    list[#list + 1] = { text = "Keep my notes up during the fight", checked = db.notesInCombat, keepShownOnClick = true,
        func = function() db.notesInCombat = not db.notesInCombat; UI:Refresh() end }
    list[#list + 1] = { text = "Escape warnings (Defile on you: Blink / Dash / Nitro ...)", checked = db.escape ~= false, keepShownOnClick = true,
        func = function() db.escape = (db.escape == false) end }
    list[#list + 1] = { text = "Take plans from the raid leader only", checked = db.leaderOnly, keepShownOnClick = true,
        func = function() db.leaderOnly = not db.leaderOnly end }
    list[#list + 1] = { text = self.unlocked and "Lock the window" or "Move the window", notCheckable = true,
        func = function() UI:SetUnlocked(not UI.unlocked) end }
    list[#list + 1] = { text = "Test (20 seconds)", notCheckable = true, func = function() BA:Test() end }
    list[#list + 1] = { text = "Test the roll window", notCheckable = true, func = function() BA.Roll:Test() end }
    list[#list + 1] = { text = "Print my plan in chat", notCheckable = true, func = function() UI:PrintPlan() end }
    list[#list + 1] = { text = "Hide this button (/ba minimap brings it back)", notCheckable = true,
        func = function() db.mm.hide = true; UI:PlaceMinimap() end }
    list[#list + 1] = { text = "Close", notCheckable = true }
    EasyMenu(list, self.menu, anchor or "cursor", 0, 0, "MENU")
end

-- ---------- the menu panel (a click on the minimap button) ----------
local function pbutton(parent, label, w, fn, tip)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22); b:SetText(label)
    b:SetScript("OnClick", fn)
    if tip then
        b:SetScript("OnEnter", function(s) GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:AddLine(label); GameTooltip:AddLine(tip, 0.85, 0.85, 0.9, true); GameTooltip:Show() end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return b
end
local cbN = 0
local function pcheck(parent, label, get, set)
    cbN = cbN + 1
    local name = "BastionAssignPanelCheck" .. cbN
    local c = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    local t = _G[name .. "Text"]
    if t then t:SetText(label); t:SetFontObject(GameFontHighlightSmall) end
    c:SetScript("OnShow", function(s) s:SetChecked(get()) end)
    c:SetScript("OnClick", function(s) set(s:GetChecked() and true or false); UI:Refresh() end)
    return c
end

function UI:BuildPanel()
    if self.panel then return self.panel end
    local db = BA:DB()
    local f = CreateFrame("Frame", "BastionAssignPanel", UIParent)
    f:SetSize(300, 372)
    f:SetPoint("TOPRIGHT", Minimap, "BOTTOMLEFT", -10, -10)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true); f:SetMovable(true); f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetTexture(0.05, 0.05, 0.07, 0.94)
    f.edge = f:CreateTexture(nil, "BORDER"); f.edge:SetPoint("TOPLEFT"); f.edge:SetPoint("TOPRIGHT"); f.edge:SetHeight(2)
    f.edge:SetTexture(1, 0.82, 0.3, 0.95)
    tinsert(UISpecialFrames, "BastionAssignPanel")
    local title = f:CreateFontString(nil, "OVERLAY"); font(title, 13, true)
    title:SetPoint("TOPLEFT", 10, -8); title:SetTextColor(1, 0.82, 0.3); title:SetText("Bastion " .. BA:VersionLabel()); BA.windowTitle = title
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)
    f.info = f:CreateFontString(nil, "OVERLAY"); font(f.info, 10, false)
    f.info:SetPoint("TOPLEFT", 10, -26); f.info:SetWidth(280); f.info:SetJustifyH("LEFT"); f.info:SetTextColor(0.75, 0.75, 0.8)

    local y = -46
    local function row(...)
        local x = 10
        for _, b in ipairs({ ... }) do b:SetPoint("TOPLEFT", x, y); x = x + b:GetWidth() + 4 end
        y = y - 26
    end
    local function head(text)
        local h = f:CreateFontString(nil, "OVERLAY"); font(h, 11, true)
        h:SetPoint("TOPLEFT", 10, y - 2); h:SetTextColor(1, 0.82, 0.3); h:SetText(text)
        y = y - 18
    end
    row(pbutton(f, "My plan", 90, function() UI:PrintPlan() end, "Your part for the boss, in chat."),
        pbutton(f, "Soft reserves", 100, function() BA.Roll:ShowBoard() end, "Who soft reserved what, live from the raid leader's RaidLeaderHelper."),
        pbutton(f, "Move", 82, function() UI:SetUnlocked(not UI.unlocked); UI:FillPanel() end, "Drag the assignments window; click again to lock it."))
    head("Layout")
    f.layoutB = {}
    local short = { names = "Names", bars = "Bars", icons = "Icons", compact = "Small" }
    local lb = {}
    for _, l in ipairs(self.LAYOUTS) do
        local b = pbutton(f, short[l[1]], 66, function() db.layout = l[1]; UI:Refresh(); UI:FillPanel() end, l[2])
        f.layoutB[l[1]] = b; lb[#lb + 1] = b
    end
    row(unpack(lb))
    head("Size")
    f.sizeB = {}
    local sb = {}
    for _, sc in ipairs({ 0.8, 1, 1.2, 1.5 }) do
        local b = pbutton(f, math.floor(sc * 100 + 0.5) .. "%", 66, function() db.scale = sc; UI:Refresh(); UI:FillPanel() end)
        f.sizeB[sc] = b; sb[#sb + 1] = b
    end
    row(unpack(sb))
    head("Options")
    local checks = {
        { "Show my notes before the pull", function() return db.showNotes end, function(v) db.showNotes = v end },
        { "Keep my notes up during the fight", function() return db.notesInCombat end, function(v) db.notesInCombat = v end },
        { "Escape warnings (Defile on you ...)", function() return db.escape ~= false end, function(v) db.escape = v end },
        { "Plans from the raid leader only", function() return db.leaderOnly end, function(v) db.leaderOnly = v end },
    }
    for _, c in ipairs(checks) do
        local cb = pcheck(f, c[1], c[2], c[3])
        cb:SetPoint("TOPLEFT", 8, y + 2); y = y - 22
    end
    head("Try it")
    row(pbutton(f, "Calls", 66, function() BA:Test() end, "Pretend calls and a warning, 20 seconds."),
        pbutton(f, "Roll", 66, function() BA.Roll:Test() end, "A pretend roll window."),
        pbutton(f, "Defile", 66, function() BA.escLast[72762] = nil; BA:Escape(72762, "test") end, "A pretend 'Defile on you' with your way out."),
        pbutton(f, "Status", 66, function() BA:Status() end, "What plan messages reached you, in chat."))
    f:SetHeight(-y + 8)
    f:Hide()
    self.panel = f
    return f
end

function UI:FillPanel()
    local f = self.panel
    if not f then return end
    local db = BA:DB()
    local cid = BA:CurrentBoss()
    local plan = cid and db.plans[cid]
    f.info:SetText(plan and ("%s: %d lines for you, from %s"):format(BA:BossName(cid), #BA:MyRules(cid), plan.from or "?")
                   or "No plan yet: the raid leader pushes it before the pull.")
    for k, b in pairs(f.layoutB) do if k == (db.layout or "names") then b:LockHighlight() else b:UnlockHighlight() end end
    for k, b in pairs(f.sizeB) do if math.abs((db.scale or 1) - k) < 0.01 then b:LockHighlight() else b:UnlockHighlight() end end
end

function UI:TogglePanel()
    local f = self:BuildPanel()
    if f:IsShown() then f:Hide() else self:FillPanel(); f:Show() end
end

function UI:PrintPlan()
    local cid = BA:CurrentBoss()
    if not cid or not BA:DB().plans[cid] then
        BA:Print("No plan yet. The raid leader pushes it before the pull. /ba status shows what this addon heard.")
        return
    end
    BA:Print("%s, your part:", BA:BossName(cid))
    local any = false
    for _, sec in ipairs(BA:Sections(cid)) do
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd25a" .. sec.title .. "|r")
        for _, l in ipairs(sec.lines) do DEFAULT_CHAT_FRAME:AddMessage("  " .. l); any = true end
    end
    if not any then DEFAULT_CHAT_FRAME:AddMessage("  nothing with your name on it") end
end

-- ---------- slash ----------
SLASH_BASTIONASSIGN1 = "/bastion"
SLASH_BASTIONASSIGN2 = "/ba"
SlashCmdList.BASTIONASSIGN = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local db = BA:DB()
    if cmd == "test" then BA:Test()
    elseif cmd == "roll" then BA.Roll:Test()
    elseif cmd == "move" or cmd == "lock" or cmd == "unlock" then UI:SetUnlocked(cmd ~= "lock" and not (cmd == "move" and UI.unlocked))
    elseif cmd == "layout" then
        local pick = UI.LAYOUTS[tonumber(arg) or 0]
        for _, l in ipairs(UI.LAYOUTS) do if l[1] == arg then pick = l end end
        if pick then db.layout = pick[1]; BA:Print("Layout: %s", pick[2]) else BA:Print("/ba layout names | bars | icons | compact (or 1-4)") end
        UI:Refresh()
    elseif cmd == "scale" then
        local s = tonumber(arg)
        if s and s >= 0.5 and s <= 2 then db.scale = s; UI:Refresh() else BA:Print("/ba scale 0.5 to 2") end
    elseif cmd == "small" then
        db.smallWarn = not db.smallWarn; UI:SizeWarning()
        BA:Print("Warnings: %s.", db.smallWarn and "small" or "big")
    elseif cmd == "minimap" then db.mm.hide = not db.mm.hide; UI:PlaceMinimap()
    elseif cmd == "plan" then UI:PrintPlan()
    elseif cmd == "status" then BA:Status()
    elseif cmd == "sr" then UI:TogglePanel("reserve")
    elseif cmd == "who" then BA:Who()
    elseif cmd == "menu" or cmd == "" then UI:TogglePanel()
    elseif cmd == "hop" then
        -- try the HoP call for 10 seconds on someone in your group (or yourself): /ba hop [name]
        local unit = "player"
        for i = 1, GetNumRaidMembers() do if (UnitName("raid" .. i) or ""):lower() == arg then unit = "raid" .. i end end
        for i = 1, GetNumPartyMembers() do if (UnitName("party" .. i) or ""):lower() == arg or (arg == "" and i == 1) then unit = "party" .. i end end
        local name = UnitName(unit) or "?"
        local _, cls = UnitClass(unit)
        local cname = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls or ""]) or (cls or "")
        BA.hopTest = { name = name, unit = unit, words = ("TEST: USE HOP ON %s %s"):format(name:upper(), cname:upper()), untilT = GetTime() + 10 }
        BA:Print("HoP test for 10 seconds on %s.%s", name, (Grid2Frame and " Their Grid2 frame pulses gold.") or " (Grid2 not loaded: no frame to pulse.)")
    elseif cmd == "innbar" then
        if InCombatLockdown() then BA:Print("Out of combat, please: the game does not let addons make click buttons in a fight.") return end
        local list = { { name = UnitName("player"), tree = 0 } }
        for i = 1, GetNumRaidMembers() do local n = UnitName("raid" .. i); if n and n ~= UnitName("player") then list[#list + 1] = { name = n, tree = 0 } end end
        for i = 1, GetNumPartyMembers() do local n = UnitName("party" .. i); if n then list[#list + 1] = { name = n, tree = 0 } end end
        while #list > 15 do table.remove(list) end
        BA.hopTestBar = { list = list, start = GetTime(), untilT = GetTime() + 15, kind = "inn" }
        BA:Print("Innervate squares test: 15 seconds, %d squares, the beat moves every 3 seconds. Clicking only prints.", #list)
    elseif cmd == "decbar" or cmd == "decurse" then
        -- Lady's decurse squares with your group for 15 seconds: every 3 seconds someone else is
        -- "cursed" (gold) and someone "mind controlled" (purple); clicks only print
        if InCombatLockdown() then BA:Print("Out of combat, please: the game does not let addons make click buttons in a fight.") return end
        BA.decTest = { start = GetTime(), untilT = GetTime() + 15 }
        BA:Print("Decurse squares test: 15 seconds. Left click = decurse, right click = Polymorph / Cyclone / Hex (both only print). The - on the strip folds it.")
    elseif cmd == "hopbar" or cmd == "squares" then
        -- the HoP squares with your group for 15 seconds: the beat moves every 3 seconds, a click prints
        if InCombatLockdown() then BA:Print("Out of combat, please: the game does not let addons make click buttons in a fight.") return end
        local list = { { name = UnitName("player"), tree = 0 } }
        for i = 1, GetNumRaidMembers() do local n = UnitName("raid" .. i); if n and n ~= UnitName("player") then list[#list + 1] = { name = n, tree = 0 } end end
        for i = 1, GetNumPartyMembers() do local n = UnitName("party" .. i); if n then list[#list + 1] = { name = n, tree = 0 } end end
        while #list > 15 do table.remove(list) end
        BA.hopTestBar = { list = list, start = GetTime(), untilT = GetTime() + 15 }
        BA:Print("HoP squares test: 15 seconds, %d squares. Drag the gold strip to move, mouse wheel on it to resize. Clicking only prints. Tip: start it, then hit a training dummy to see it in combat.", #list)
    elseif cmd == "arrow" then
        -- try the arrow on a party / raid member: /ba arrow Name (for 10 seconds)
        local unit
        for i = 1, GetNumRaidMembers() do if (UnitName("raid" .. i) or ""):lower() == arg then unit = "raid" .. i end end
        for i = 1, GetNumPartyMembers() do if (UnitName("party" .. i) or ""):lower() == arg then unit = "party" .. i end end
        if not unit then BA:Print("/ba arrow <name of someone in your group>") return end
        local x = { text = "TEST: RUN TO " .. UnitName(unit):upper(), untilT = GetTime() + 10, start = GetTime(), arrowTo = unit, id = "test" }
        BA.esc = x; UI:ShowEscape(x)
    elseif cmd == "escape" or cmd == "defile" then
        -- a pretend "Defile on you" with your class's way out
        BA.escLast[72762] = nil
        BA:Escape(72762, "test")
    elseif cmd == "reset" then
        db.pos = nil
        if UI.win then UI.win:ClearAllPoints(); UI.win:SetPoint("CENTER", UIParent, "CENTER", 330, 60) end
        BA:Print("Window back in the middle.")
    else
        BA:Print("v%s. /bastion (the window), /bastion sr, /bastion who, /ba test, /ba roll, /ba defile, /ba hop, /ba hopbar, /ba innbar, /ba decbar, /ba status, /ba move, /ba layout names|bars|icons|compact, /ba scale 1.2, /ba small (small warnings), /ba plan, /ba minimap, /ba reset", BA.VERSION)
    end
end

-- ---------- the HoP squares (Saurfang, for the Rets) ----------
-- 30 Nov: "a list of people as squares with buttons to click on them, draggable,
-- scalable, only on Saurfang, the square heart-beating to cast it on".
-- WoW lets an addon set up "click to cast" buttons only OUT of combat; in combat
-- they cannot be shown, hidden, moved or pointed at someone else (anti-bot rule).
-- So the squares are made before the pull, one per ranged caster / healer, each
-- casting Hand of Protection on that person by name. In the fight they only change
-- how see-through they are (that is allowed): all dim, the one to HoP bright with a
-- gold glow beating. A dim square still casts if clicked, so they stay faint.
local HOPBAR_MAX, HOPBAR_COLS, SQ = 15, 5, 38
local DECBAR_MAX = 25
local hopbar, decbar
local function classRGBByName(name)
    for i = 1, GetNumRaidMembers() do
        local n, _, _, _, _, c = GetRaidRosterInfo(i)
        if n == name and c and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c] then local k = RAID_CLASS_COLORS[c]; return k.r, k.g, k.b end
    end
    local _, c = UnitClass(BA.UnitOf and BA.UnitOf(name) or "player")
    local k = c and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c]
    if k then return k.r, k.g, k.b end
    return 0.8, 0.8, 0.85
end

-- One squares bar (HoP / Innervate, or Lady's decurse bar): a draggable strip on top,
-- the mouse wheel on it for the size, a "-" button to fold it away, secure squares under it.
local function buildBar(gname, dbKey, max, defX, defY, prefix)
    local db = BA:DB()
    db[dbKey] = db[dbKey] or {}
    local f = CreateFrame("Frame", gname, UIParent)
    f:SetSize(HOPBAR_COLS * (SQ + 4) + 8, 40)
    local pos = db[dbKey].pos
    if pos then f:SetPoint(pos[1], UIParent, pos[1], pos[2], pos[3]) else f:SetPoint("CENTER", UIParent, "CENTER", defX, defY) end
    f:SetScale(db[dbKey].scale or 1)
    f:SetMovable(true); f:SetClampedToScreen(true)
    f.dbKey, f.max, f.fullH = dbKey, max, 40
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetTexture(0, 0, 0, 0.5)
    -- the handle: drag to move, mouse wheel to resize (out of combat: the game locks it in a fight)
    local hd = CreateFrame("Frame", nil, f)
    hd:SetPoint("TOPLEFT"); hd:SetPoint("TOPRIGHT"); hd:SetHeight(16)
    hd:EnableMouse(true); hd:EnableMouseWheel(true)
    hd:RegisterForDrag("LeftButton")
    hd.bg = hd:CreateTexture(nil, "ARTWORK"); hd.bg:SetAllPoints(); hd.bg:SetTexture(0.3, 0.24, 0.06, 0.9)
    hd.text = hd:CreateFontString(nil, "OVERLAY"); font(hd.text, 10, true); hd.text:SetPoint("LEFT", 4, 0)
    hd.text:SetText("|cffffd25aHand of Protection|r  |cff9a9aa0drag / wheel = size|r")
    hd:SetScript("OnDragStart", function() if not InCombatLockdown() then f:StartMoving() end end)
    hd:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local pt, _, _, x, y = f:GetPoint(1)
        BA:DB()[dbKey].pos = { pt or "CENTER", x or 0, y or 0 }
    end)
    hd:SetScript("OnMouseWheel", function(_, d)
        if InCombatLockdown() then return end
        local sc = math.max(0.6, math.min(1.8, (BA:DB()[dbKey].scale or 1) + d * 0.1))
        BA:DB()[dbKey].scale = sc
        f:SetScale(sc)
    end)
    -- 1 Dec: "-" folds the squares away (for raid frames under them), "+" brings them back
    local mb = CreateFrame("Button", nil, hd)
    mb:SetSize(16, 14); mb:SetPoint("RIGHT", -2, 0)
    mb.bg = mb:CreateTexture(nil, "BACKGROUND"); mb.bg:SetAllPoints(); mb.bg:SetTexture(0, 0, 0, 0.7)
    mb.t = mb:CreateFontString(nil, "OVERLAY"); font(mb.t, 13, true); mb.t:SetPoint("CENTER", 0, 1)
    mb.t:SetText(db[dbKey].mini and "+" or "-")
    mb:SetScript("OnClick", function()
        local d = BA:DB()[dbKey]
        d.mini = not d.mini
        UI:ApplyMini(f)
    end)
    mb:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(BA:DB()[dbKey].mini and "Show the squares again" or "Fold the squares away (only the strip stays)")
        GameTooltip:AddLine("In a fight the game locks click buttons: they fade now and fold after the fight.", 0.7, 0.7, 0.75, true)
        GameTooltip:Show()
    end)
    mb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    hd.mini = mb
    f.head = hd
    f.sq = {}
    for i = 1, max do
        local b = CreateFrame("Button", prefix .. i, f, "SecureActionButtonTemplate")
        b:SetSize(SQ, SQ)
        local col, row = (i - 1) % HOPBAR_COLS, math.floor((i - 1) / HOPBAR_COLS)
        b:SetPoint("TOPLEFT", 4 + col * (SQ + 4), -20 - row * (SQ + 14))
        b:RegisterForClicks("AnyUp")
        b.color = b:CreateTexture(nil, "BACKGROUND"); b.color:SetAllPoints()
        b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetPoint("CENTER"); b.icon:SetSize(SQ - 10, SQ - 10)
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local _, _, tex = GetSpellInfo(10278)
        b.icon:SetTexture(tex or "Interface\\Icons\\Spell_Holy_SealOfProtection")
        b.icon:SetAlpha(0.25)
        -- the beat: a glow and a growing frame, both plain textures (not locked in combat)
        b.glow = b:CreateTexture(nil, "OVERLAY"); b.glow:SetPoint("CENTER"); b.glow:SetTexture(1, 0.82, 0.2, 0.55); b.glow:Hide()
        b.name = b:CreateFontString(nil, "OVERLAY"); font(b.name, 9, true); b.name:SetPoint("TOP", b, "BOTTOM", 0, -1)
        b.name:SetWidth(SQ + 6)
        b:Hide()
        f.sq[i] = b
    end
    f:SetScript("OnUpdate", function(s)
        local lits = s.lits or (s.lit and { s.lit })
        if not lits or #lits == 0 then return end
        local ph = (GetTime() * 1.6) % 1
        local beat = (ph < 0.12 and ph / 0.12) or (ph < 0.24 and (0.24 - ph) / 0.12) or (ph > 0.3 and ph < 0.4 and (ph - 0.3) / 0.1 * 0.6)
                     or (ph >= 0.4 and ph < 0.5 and (0.5 - ph) / 0.1 * 0.6) or 0
        for _, lit in ipairs(lits) do
            local g = (SQ + 6) * (1 + 0.35 * beat)
            lit.glow:SetSize(g, g)
            lit.glow:SetAlpha(0.35 + 0.65 * beat)
            lit.icon:SetSize((SQ - 10) * (1 + 0.25 * beat), (SQ - 10) * (1 + 0.25 * beat))
        end
    end)
    f:Hide()
    return f
end

-- fold / unfold: out of combat the squares hide (nothing left to click by mistake);
-- in a fight they can only fade, and fold once the fight ends
function UI:ApplyMini(f)
    if not f then return end
    local mini = BA:DB()[f.dbKey].mini
    f.head.mini.t:SetText(mini and "+" or "-")
    if InCombatLockdown() then f.pendingMini = true return end
    f.pendingMini = nil
    for _, b in ipairs(f.sq) do
        if mini or not b.who then b:Hide() else b:Show() end
    end
    f:SetHeight(mini and 16 or f.fullH)
end

function UI:BuildHopBar()
    if hopbar then return hopbar end
    hopbar = buildBar("BastionHopBar", "hopBar", HOPBAR_MAX, 260, -60, "BastionHopSquare")
    self.hopbar = hopbar
    return hopbar
end

-- Out of combat only: point the squares at these people ({ {name, tree}, ... }).
-- test = true: a click prints instead of casting. HoP squares: right click = Hand of
-- Salvation on that person (1 Dec).
function UI:SetHopSquares(list, test, kind)
    if InCombatLockdown() then return false end
    local f = self:BuildHopBar()
    local K = BA.SQUARE_KINDS[kind or "hop"] or BA.SQUARE_KINDS.hop
    local salv = (kind or "hop") == "hop" and (GetSpellInfo(1038) or "Hand of Salvation")
    f.head.text:SetText("|cffffd25a" .. K.name .. "|r" .. (salv and "  |cff9a9aa0right: Salvation|r" or "  |cff9a9aa0drag / wheel = size|r"))
    local _, _, ktex = GetSpellInfo(K.spell)
    local mini = BA:DB().hopBar.mini
    for i, b in ipairs(f.sq) do
        local e = list[i]
        if ktex then b.icon:SetTexture(ktex) end
        if e then
            local spell = GetSpellInfo(K.spell) or K.name
            b:SetAttribute("type", "macro")
            if test then
                b:SetAttribute("macrotext", ("/run Bastion:Print(\"Test: you would cast %s on %s.\")"):format(K.name, e.name))
            else
                b:SetAttribute("macrotext", ("/cast [target=%s] %s"):format(e.name, spell))
            end
            if salv then
                b:SetAttribute("type2", "macro")
                b:SetAttribute("macrotext2", test and ("/run Bastion:Print(\"Test: right click, you would cast %s on %s.\")"):format(salv, e.name)
                                                   or ("/cast [target=%s] %s"):format(e.name, salv))
            else
                b:SetAttribute("type2", nil); b:SetAttribute("macrotext2", nil)
            end
            local r, g, bl = classRGBByName(e.name)
            b.color:SetTexture(r * 0.45, g * 0.45, bl * 0.45, 0.9)
            b.name:SetText(e.name)
            b.name:SetTextColor(r, g, bl)
            b.who = e.name
            if mini then b:Hide() else b:Show() end
        else
            b.who = nil
            b:Hide()
        end
    end
    local rows = math.max(1, math.ceil(math.min(#list, HOPBAR_MAX) / HOPBAR_COLS))
    f.fullH = 22 + rows * (SQ + 14)
    f:SetHeight(mini and 16 or f.fullH)
    f.head.mini.t:SetText(mini and "+" or "-")
    f.names = list
    f.test = test
    return true
end

-- ---------- Lady: the decurse squares (1 Dec) ----------
-- "give them the whole raid in a window and they click to decurse": for raiders who can
-- remove a curse (Remove Curse / Cleanse Spirit), on Lady: one square per raider, by raid
-- group. Left click: the decurse on them. Right click: Polymorph (mage) / Cyclone (druid) /
-- Hex (shaman, 51514, trained at 80) for the mind controlled. Cursed: the square beats gold; mind
-- controlled: purple. "-" folds it for people whose raid frames sit there.
function UI:BuildDecBar()
    if decbar then return decbar end
    decbar = buildBar("BastionDecurseBar", "decBar", DECBAR_MAX, -260, -60, "BastionDecSquare")
    self.decbar = decbar
    return decbar
end

function UI:SetDecSquares(names, spells, test)
    if InCombatLockdown() then return false end
    local f = self:BuildDecBar()
    f.head.text:SetText("|cffffd25a" .. spells.left .. "|r" .. (spells.right and ("  |cffb07cffright: " .. spells.right .. "|r") or ""))
    local _, _, ltex = GetSpellInfo(spells.left)
    local mini = BA:DB().decBar.mini
    for i, b in ipairs(f.sq) do
        local n = names[i]
        if n then
            b:SetAttribute("type", "macro")
            b:SetAttribute("macrotext", test and ("/run Bastion:Print(\"Test: you would cast %s on %s.\")"):format(spells.left, n)
                                              or ("/cast [target=%s] %s"):format(n, spells.left))
            if spells.right then
                b:SetAttribute("type2", "macro")
                b:SetAttribute("macrotext2", test and ("/run Bastion:Print(\"Test: right click, you would cast %s on %s.\")"):format(spells.right, n)
                                                   or ("/cast [target=%s] %s"):format(n, spells.right))
            else
                b:SetAttribute("type2", nil); b:SetAttribute("macrotext2", nil)
            end
            if ltex then b.icon:SetTexture(ltex) end
            local r, g, bl = classRGBByName(n)
            b.color:SetTexture(r * 0.45, g * 0.45, bl * 0.45, 0.9)
            b.name:SetText(n)
            b.name:SetTextColor(r, g, bl)
            b.who = n
            if mini then b:Hide() else b:Show() end
        else
            b.who = nil
            b:Hide()
        end
    end
    local rows = math.max(1, math.ceil(math.min(#names, DECBAR_MAX) / HOPBAR_COLS))
    f.fullH = 22 + rows * (SQ + 14)
    f:SetHeight(mini and 16 or f.fullH)
    f.head.mini.t:SetText(mini and "+" or "-")
    f.spells, f.test = spells, test
    return true
end

-- every tick: names = the raid (nil: no bar), cursed / mcd = { [name] = true }
function UI:UpdateDecBar(names, cursed, mcd, spells)
    local f = decbar
    if not InCombatLockdown() then
        if names and #names > 0 then
            local key = table.concat(names, ",") .. "#" .. spells.left .. "#" .. tostring(spells.right) .. (BA.decTest and "#t" or "")
            if not f or f.key ~= key then
                self:SetDecSquares(names, spells, BA.decTest and true or false)
                f = decbar
                f.key = key
            end
            f:Show()
        elseif f then
            f:Hide()
            f.key = nil
        end
        if f and f.pendingMini then self:ApplyMini(f) end
    end
    if not (f and f:IsShown()) then return end
    local mini = BA:DB().decBar.mini
    local inFight = UnitAffectingCombat("player")
    local _, _, ltex = GetSpellInfo(f.spells and f.spells.left or "")
    local _, _, rtex = GetSpellInfo(f.spells and f.spells.right or "")
    f.lits = {}
    for _, b in ipairs(f.sq) do
        if b.who then
            local m, c = mcd and mcd[b.who], cursed and cursed[b.who]
            if m or c then
                b:SetAlpha(1); b.icon:SetAlpha(1); b.glow:Show()
                if m then b.glow:SetTexture(0.7, 0.3, 1, 0.6); if rtex then b.icon:SetTexture(rtex) end
                else b.glow:SetTexture(1, 0.82, 0.2, 0.55); if ltex then b.icon:SetTexture(ltex) end end
                f.lits[#f.lits + 1] = b
            else
                b:SetAlpha(mini and 0.06 or ((inFight or BA.decTest) and 0.35 or 0.6)); b.icon:SetAlpha(0.25); b.glow:Hide()
                if ltex then b.icon:SetTexture(ltex) end
            end
        end
    end
end

-- Every tick: which square beats (or none). Showing and hiding only out of combat.
function UI:UpdateHopBar(want, target, kind)
    local f = hopbar
    if not InCombatLockdown() then
        if want and #want > 0 then
            local key = {}
            for _, e in ipairs(want) do key[#key + 1] = e.name end
            key = table.concat(key, ",") .. (BA.hopTestBar and "#t" or "") .. "#" .. tostring(kind)
            if not f or f.key ~= key then
                self:SetHopSquares(want, BA.hopTestBar and true or false, kind)
                f = hopbar
                f.key = key
            end
            f:Show()
        elseif f then
            f:Hide()
            f.key = nil
        end
        if f and f.pendingMini then self:ApplyMini(f) end
    end
    if not (f and f:IsShown()) then return end
    f.lit, f.lits = nil, nil
    local inFight = UnitAffectingCombat("player")
    local mini = BA:DB().hopBar and BA:DB().hopBar.mini
    for _, b in ipairs(f.sq) do
        if b.who then
            if b.who == target then
                b:SetAlpha(1); b.icon:SetAlpha(1); b.glow:Show(); f.lit = b
            else
                b:SetAlpha(mini and 0.06 or ((inFight or BA.hopTestBar) and 0.35 or 0.6)); b.icon:SetAlpha(0.25); b.glow:Hide()
            end
        end
    end
end
