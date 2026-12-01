-- Bastion Assignments: the roll window, for raiders without RaidLeaderHelper.
--
-- When the master looter's RLH calls a roll it sends "masterloot:rollstart"
-- (prefix RLH) with the item, the seconds and the soft reservers. This shows the
-- same popup RLH users get: the item, who soft reserved it, a countdown, and
-- MS (/roll 100), OS (/roll 99), Tmog (/roll 98) and Pass. A raider with
-- several reserves on the item gets one roll per reserve. Pass is the only
-- thing this addon ever sends (so the master looter sees PASS, not silence).
-- With RLH installed this stays out of the way: RLH shows its own popup.

local BA = BastionAssign
local R = {}
BA.Roll = R
R.PREFIXES = { RLH = true, RMS = true }   -- RMS: RLH's old prefix
local KIND_NAMES = { MS = "mainspec", OS = "offspec", TM = "transmog" }

-- master looter, raid leader or assistant (RLH's own rule)
function R.Allowed(sender)
    if not sender then return false end
    if sender == UnitName("player") then return true end
    local method, _, raidId = GetLootMethod()
    if method == "master" and raidId and raidId > 0 and UnitName("raid" .. raidId) == sender then return true end
    local n = GetNumRaidMembers()
    if n == 0 then return GetNumPartyMembers() > 0 end
    for i = 1, n do
        local name, rank = GetRaidRosterInfo(i)
        if name == sender then return (rank or 0) >= 1 end
    end
    return false
end

-- "Playerone:2^Playertwo^+3" -> { {player, slots} }, how many more did not fit
function R.ParseSR(str)
    local out, more = {}, 0
    for one in tostring(str or ""):gmatch("[^%^]+") do
        local plus = one:match("^%+(%d+)$")
        if plus then more = tonumber(plus)
        else
            local name, n = one:match("^([^:]+):?(%d*)$")
            if name then out[#out + 1] = { player = name, slots = tonumber(n) or 1 } end
        end
    end
    return out, more
end

local recent = {}
function R:OnMessage(prefix, msg, sender)
    if not self.PREFIXES[prefix] then return end
    -- RLH can send the same body on two prefixes: act on the first copy
    local key = (sender or "?") .. "\0" .. (msg or "")
    if recent[key] and GetTime() - recent[key] < 1 then return end
    recent[key] = GetTime()
    local module, cmd, body = (msg or ""):match("^([^:]+):([^:]+):(.*)$")
    if module == "softres" and (cmd == "bl" or cmd == "be" or cmd == "bo" or cmd == "me") then
        if R.Allowed(sender) then R:OnBoard(cmd, BA.Decode(body), sender) end
        return
    end
    if module ~= "masterloot" then return end
    if RaidLeaderHelper then return end            -- RLH shows its own popup
    if not R.Allowed(sender) then return end
    local p = BA.Decode(body)
    if cmd == "rollstart" then self:Show(tonumber(p.item), tonumber(p.dur) or 8, p.sr, p.so)
    elseif cmd == "rollend" then if self.win then self.win:Hide() end end
end

-- ---------- the window (1 Dec: redrawn) ----------
-- Fixes: the reserver line could wrap over the status line (fixed spots), the
-- buttons stayed clickable at 0.0s, and the window never grew for long lists.
-- Now every part sits under the one above it and the window takes their height.
local FONT = "Fonts\\FRIZQT__.TTF"
local W = 300
local BUTTONS = {
    { key = "ms",   label = "MS",    sub = "1-100", rgb = { 0.16, 0.58, 0.22 }, tip = "Mainspec: /roll 1-100. Beats every OS and Transmog roll." },
    { key = "os",   label = "OS",    sub = "1-99",  rgb = { 0.17, 0.38, 0.70 }, tip = "Offspec: /roll 1-99. Beats Transmog, loses to any MS roll." },
    { key = "tm",   label = "Tmog",  sub = "1-98", rgb = { 0.50, 0.27, 0.66 }, tip = "Transmog / looks: /roll 1-98. Lowest priority." },
    { key = "pass", label = "Pass",  sub = "",         rgb = { 0.32, 0.32, 0.36 }, tip = "Sit this one out (shows as PASS to the master looter)." },
}

local function classHex(name)
    local cls
    if name == UnitName("player") then cls = select(2, UnitClass("player")) end
    for i = 1, GetNumRaidMembers() do
        local n, _, _, _, _, c = GetRaidRosterInfo(i)
        if n == name then cls = c break end
    end
    local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    if not c then return "|cffd8d8e0" end
    return ("|cff%02x%02x%02x"):format(math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end

-- a flat coloured button: grey and see-through when it is off
local function setOn(b, on)
    if on then b:Enable(); b:SetAlpha(1) else b:Disable(); b:SetAlpha(0.3) end
end
R.SetOn = setOn

local function button(f, spec, x, fn)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(68, 30)
    b:SetPoint("BOTTOMLEFT", x, 8)
    local r, g, bl = spec.rgb[1], spec.rgb[2], spec.rgb[3]
    b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(); b.bg:SetTexture(r, g, bl, 0.9)
    b.top = b:CreateTexture(nil, "BORDER"); b.top:SetPoint("TOPLEFT"); b.top:SetPoint("TOPRIGHT"); b.top:SetHeight(1)
    b.top:SetTexture(math.min(1, r + 0.35), math.min(1, g + 0.35), math.min(1, bl + 0.35), 0.9)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetTexture(1, 1, 1, 0.14)
    b.label = b:CreateFontString(nil, "OVERLAY"); b.label:SetFont(FONT, 12, "OUTLINE")
    b.label:SetText(spec.label)
    if spec.sub ~= "" then
        b.label:SetPoint("TOP", 0, -4)
        b.sub = b:CreateFontString(nil, "OVERLAY"); b.sub:SetFont(FONT, 8, ""); b.sub:SetPoint("BOTTOM", 0, 4)
        b.sub:SetTextColor(0.92, 0.92, 0.95); b.sub:SetText(spec.sub)
    else
        b.label:SetPoint("CENTER", 0, 0)
    end
    b:SetScript("OnClick", fn)
    b:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine(spec.label .. (spec.sub ~= "" and ("  |cffb0b0b8" .. spec.sub .. "|r") or ""))
        GameTooltip:AddLine(spec.tip, 0.85, 0.85, 0.9, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function R:Build()
    if self.win then return self.win end
    local f = CreateFrame("Frame", "BastionAssignRoll", UIParent)
    f:SetSize(W, 150)
    local pos = BA:DB().rollPos
    if pos then f:SetPoint(pos[1], UIParent, pos[1], pos[2], pos[3]) else f:SetPoint("TOP", 0, -200) end
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true); f:SetMovable(true); f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local point, _, _, x, y = s:GetPoint(1)
        BA:DB().rollPos = { point or "TOP", x or 0, y or 0 }
    end)
    f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetTexture(0.04, 0.04, 0.06, 0.94)
    -- a soft glow behind the item in its quality colour
    f.glow = f:CreateTexture(nil, "BORDER"); f.glow:SetPoint("TOPLEFT"); f.glow:SetPoint("TOPRIGHT"); f.glow:SetHeight(58)
    f.glow:SetTexture("Interface\\Buttons\\WHITE8X8"); f.glow:SetGradientAlpha("VERTICAL", 0, 0, 0, 0, 0.6, 0.4, 1, 0.22)
    f.edge = f:CreateTexture(nil, "ARTWORK"); f.edge:SetPoint("TOPLEFT"); f.edge:SetPoint("TOPRIGHT"); f.edge:SetHeight(2)
    f.edge:SetTexture(1, 0.82, 0.3, 0.95)
    tinsert(UISpecialFrames, "BastionAssignRoll")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(24, 24); close:SetPoint("TOPRIGHT", 2, 2)

    -- the item: a 40px icon in a quality-coloured frame, the name, what kind of item it is
    f.iconBorder = f:CreateTexture(nil, "ARTWORK"); f.iconBorder:SetSize(44, 44); f.iconBorder:SetPoint("TOPLEFT", 10, -12)
    f.iconBorder:SetTexture(1, 0.82, 0.3, 1)
    f.icon = f:CreateTexture(nil, "OVERLAY"); f.icon:SetSize(40, 40); f.icon:SetPoint("CENTER", f.iconBorder, "CENTER")
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.name = f:CreateFontString(nil, "OVERLAY"); f.name:SetFont(FONT, 13, "OUTLINE")
    f.name:SetPoint("TOPLEFT", f.iconBorder, "TOPRIGHT", 8, -3); f.name:SetWidth(W - 90); f.name:SetJustifyH("LEFT")
    f.kind = f:CreateFontString(nil, "OVERLAY"); f.kind:SetFont(FONT, 10, "")
    f.kind:SetPoint("BOTTOMLEFT", f.iconBorder, "BOTTOMRIGHT", 8, 3); f.kind:SetTextColor(0.65, 0.65, 0.7); f.kind:SetJustifyH("LEFT")
    local hover = CreateFrame("Button", nil, f)
    hover:SetPoint("TOPLEFT", f.iconBorder, "TOPLEFT"); hover:SetSize(W - 50, 44)
    hover:SetScript("OnEnter", function(s)
        if not f.itemID then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink("item:" .. f.itemID); GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- the countdown: a bar that drains, green to red, the seconds on it
    f.barBack = f:CreateTexture(nil, "ARTWORK"); f.barBack:SetPoint("TOPLEFT", 10, -64); f.barBack:SetSize(W - 20, 14)
    f.barBack:SetTexture(0, 0, 0, 0.6)
    f.bar = f:CreateTexture(nil, "OVERLAY"); f.bar:SetPoint("TOPLEFT", f.barBack, "TOPLEFT"); f.bar:SetSize(W - 20, 14)
    f.bar:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    f.timer = f:CreateFontString(nil, "OVERLAY"); f.timer:SetFont(FONT, 11, "OUTLINE"); f.timer:SetPoint("CENTER", f.barBack, "CENTER", 0, 0)

    -- who reserved it, then your rolls, then what is going on
    f.srHead = f:CreateFontString(nil, "OVERLAY"); f.srHead:SetFont(FONT, 9, "OUTLINE"); f.srHead:SetTextColor(1, 0.82, 0.35)
    f.srHead:SetPoint("TOPLEFT", f.barBack, "BOTTOMLEFT", 0, -8); f.srHead:SetText("SOFT RESERVED BY")
    f.sr = f:CreateFontString(nil, "OVERLAY"); f.sr:SetFont(FONT, 11, "")
    f.sr:SetPoint("TOPLEFT", f.srHead, "BOTTOMLEFT", 0, -3); f.sr:SetWidth(W - 20); f.sr:SetJustifyH("LEFT")
    f.status = f:CreateFontString(nil, "OVERLAY"); f.status:SetFont(FONT, 10, "")
    f.status:SetTextColor(0.75, 0.75, 0.8); f.status:SetWidth(W - 20); f.status:SetJustifyH("LEFT")

    local x = 10
    for _, spec in ipairs(BUTTONS) do
        local fn
        if spec.key == "pass" then
            fn = function()
                local ch = GetNumRaidMembers() > 0 and "RAID" or (GetNumPartyMembers() > 0 and "PARTY")
                if ch and f.itemID then SendAddonMessage("RLH", "masterloot:pass:item=" .. f.itemID, ch) end
                R:Rolled("PASS")
            end
        else
            local hi = ({ ms = 100, os = 99, tm = 98 })[spec.key]
            local kind = ({ ms = "MS", os = "OS", tm = "TM" })[spec.key]
            fn = function() RandomRoll(1, hi); R:Rolled(kind) end
        end
        f[spec.key] = button(f, spec, x, fn)
        x = x + 70
    end

    f:SetScript("OnUpdate", function(s)
        if not s.deadline then return end
        local rem = s.deadline - GetTime()
        if rem <= -3 then s:Hide() return end
        if rem <= 0 then
            if not s.timeUp then
                s.timeUp = true
                setOn(s.ms, false); setOn(s.os, false); setOn(s.tm, false); setOn(s.pass, false)
                if (s.left or 0) > 0 then s.status:SetText("|cffff6060Time is up.|r") end
            end
            s.bar:SetWidth(0.01); s.bar:Hide()
            s.timer:SetText("|cffff5050TIME'S UP|r")
            return
        end
        local frac = math.min(1, rem / (s.duration or 8))
        s.bar:Show(); s.bar:SetWidth(math.max(0.01, (W - 20) * frac))
        -- green above half, yellow, red in the last 3 seconds
        if rem <= 3 then s.bar:SetVertexColor(0.9, 0.2, 0.2)
        elseif frac > 0.5 then s.bar:SetVertexColor(0.2, 0.8, 0.3)
        else s.bar:SetVertexColor(0.95, 0.75, 0.2) end
        s.timer:SetText(("%.1fs"):format(rem))
    end)
    f:Hide()
    self.win = f
    return f
end

-- stack the parts under each other and size the window to them
function R:Layout()
    local f = self.win
    local hasSR = (f.sr:GetText() or "") ~= ""
    if hasSR then f.srHead:Show(); f.sr:Show() else f.srHead:Hide(); f.sr:Hide() end
    f.status:ClearAllPoints()
    local y = 64 + 14 + 8                                    -- under the bar
    if hasSR then
        f.status:SetPoint("TOPLEFT", f.sr, "BOTTOMLEFT", 0, -8)
        y = y + 9 + 3 + (tonumber(f.sr:GetStringHeight()) or 12) + 8
    else
        f.status:SetPoint("TOPLEFT", f.barBack, "BOTTOMLEFT", 0, -8)
    end
    y = y + (tonumber(f.status:GetStringHeight()) or 12) + 10 + 30 + 8   -- the status, a gap, the buttons
    f:SetHeight(y)
end

-- "Your rolls: 1 of 2 used" with dots: green = still to roll, grey = used
local function pips(total, left)
    if total <= 1 then return "" end
    local out = {}
    for i = 1, total do out[#out + 1] = (i <= total - left) and "|cff606068o|r" or "|cff60ff60o|r" end
    return " " .. table.concat(out, "")
end

-- One roll per soft reserve on the item (at least one); Pass ends it.
function R:Rolled(kind)
    local f = self.win
    if kind == "PASS" then
        f.left = 0
        setOn(f.ms, false); setOn(f.os, false); setOn(f.tm, false); setOn(f.pass, false)
        f.status:SetText("|cffb0b0b8You passed on this item.|r")
        self:Layout()
        return
    end
    f.left = (f.left or 1) - 1
    setOn(f.pass, false)
    if f.left > 0 then
        f.status:SetText(("|cff60ff60You rolled %s.|r %d more roll%s (one per soft reserve)%s"):format(KIND_NAMES[kind], f.left,
            f.left == 1 and "" or "s", pips(f.total, f.left)))
    else
        setOn(f.ms, false); setOn(f.os, false); setOn(f.tm, false)
        f.status:SetText(f.total > 1 and ("|cff60ff60All %d rolls used.|r Good luck!%s"):format(f.total, pips(f.total, 0))
                         or ("|cff60ff60You rolled %s.|r Good luck!"):format(KIND_NAMES[kind]))
    end
    self:Layout()
end

function R:Show(itemID, duration, srWire, so)
    if not itemID then return end
    local f = self:Build()
    f.itemID, f.duration, f.deadline, f.timeUp = itemID, duration or 8, GetTime() + (duration or 8), nil
    setOn(f.ms, true); setOn(f.os, true); setOn(f.tm, true); setOn(f.pass, true)
    local list, more = R.ParseSR(srWire)
    local me, mine, names = UnitName("player"), 0, {}
    for _, e in ipairs(list) do
        local n = classHex(e.player) .. e.player .. "|r"
        if e.player == me then n = "|TInterface\\RAIDFRAME\\ReadyCheck-Ready:12:12|t" .. n end   -- you: a green tick
        names[#names + 1] = (e.slots > 1) and (n .. " |cffffd25ax" .. e.slots .. "|r") or n
        if e.player == me then mine = e.slots end
    end
    if more > 0 then names[#names + 1] = "|cff9a9aa0+" .. more .. " more|r" end
    if srWire == nil then f.sr:SetText("")   -- an older RLH called it: no reserver list sent
    else f.sr:SetText(#names > 0 and table.concat(names, "|cff606068,|r ") or "|cff9a9aa0Nobody: open roll|r") end
    f.total = math.max(1, mine)
    f.left = f.total
    if tostring(so) == "1" and mine == 0 and more == 0 and #list > 0 then
        -- SR > MS > OS: a reserved item is rolled by its reservers only (when one of them is here)
        f.left = 0
        setOn(f.ms, false); setOn(f.os, false); setOn(f.tm, false); setOn(f.pass, false)
        f.status:SetText("|cffff9050Soft reserved: only the reservers roll on this one.|r")
    else
        f.status:SetText(f.total > 1 and ("|cff60ff60You reserved it %d times: %d rolls.|r MS beats OS beats Tmog.%s"):format(f.total, f.total, pips(f.total, f.total))
                         or "MS beats OS beats Tmog: the highest roll in the best group wins.")
    end
    local function paint(id)
        local name, link, quality, _, _, itype, isub, _, equip, tex = GetItemInfo(id)
        f.name:SetText(link or name or ("item:" .. id))
        f.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
        local r, g, b = 1, 0.82, 0.3
        if quality and GetItemQualityColor then
            local qr, qg, qb = GetItemQualityColor(quality)
            if qr then r, g, b = qr, qg, qb end
        end
        f.iconBorder:SetTexture(r, g, b, 1)
        f.edge:SetTexture(r, g, b, 0.95)
        f.glow:SetGradientAlpha("VERTICAL", r, g, b, 0, r, g, b, 0.22)
        local slot = equip and equip ~= "" and _G[equip] or nil
        local kindText = (slot and isub and (slot .. ", " .. isub)) or isub or itype or ""
        f.kind:SetText(kindText)
        return link
    end
    if not paint(itemID) then
        -- not cached yet: ask the server via the tooltip, repaint shortly after
        GameTooltip:SetOwner(UIParent, "ANCHOR_NONE"); GameTooltip:SetHyperlink("item:" .. itemID); GameTooltip:Hide()
        f.retry = 0
        local t = CreateFrame("Frame")
        t:SetScript("OnUpdate", function(s, el)
            f.retry = f.retry + el
            if f.retry < 0.8 then return end
            s:SetScript("OnUpdate", nil)
            if f.itemID == itemID then paint(itemID) end
        end)
    end
    self:Layout()
    f:Show()
    if PlaySound then PlaySound("igMainMenuOpen") end
end

-- /ba roll: a pretend roll (Shadowmourne-era sample item, you as a double reserver)
function R:Test()
    self:Show(50274, 15, (UnitName("player") or "You") .. ":2^Raidername^Othername:3")
end


-- ---------- the SR board: who soft reserved what ----------
-- Sent by the raid leader's / an assistant's RaidLeaderHelper (0.8.16+): one
-- line per player when it changes, the whole list when we ask (login, joining
-- the raid, the Refresh button). Read only: this addon never sends reserves.
function R:Board()
    local db = BA:DB()
    db.board = db.board or { players = {} }
    return db.board
end

function R:OnBoard(cmd, p, sender)
    local b = self:Board()
    if p.s and b.sid ~= p.s then
        -- a new SR list (the officer reset it): forget the old one
        b.sid, b.players = p.s, {}
    end
    if cmd == "me" then
        -- the SR officer's answer about you: limit, used, open, main
        R.me = { l = tonumber(p.l) or 0, u = tonumber(p.u) or 0, o = p.o == "1", m = (p.m ~= "" and p.m) or nil, at = GetTime(), from = sender }
        b.open = R.me.o
        if BA.Hub then BA.Hub:Refresh() end
        return
    end
    b.from, b.at = sender, time()
    if p.o then b.open = (p.o == "1") end
    if cmd == "bo" then if BA.Hub then BA.Hub:Refresh() end return end
    if cmd == "bl" and p.p then
        local ids = {}
        for id in tostring(p.i or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
        b.players[p.p] = (#ids > 0) and ids or nil
        if self.pending then self.pending[p.p] = true end
    elseif cmd == "be" then
        -- end of a full list: players it did not mention have no reserves any more
        if self.pending then
            for name in pairs(b.players) do if not self.pending[name] then b.players[name] = nil end end
            self.pending = nil
        end
    end
    if self.srWin and self.srWin:IsShown() then self:FillBoard() end
    if BA.Hub then BA.Hub:Refresh() end
end

-- Who runs the SR list: the officer whose board we hear, else the raid / party leader.
function R:Officer()
    local b = self:Board()
    local inGroup = function(n)
        for i = 1, GetNumRaidMembers() do if GetRaidRosterInfo(i) == n then return true end end
        for i = 1, GetNumPartyMembers() do if UnitName("party" .. i) == n then return true end end
        return false
    end
    if b.from and inGroup(b.from) then return b.from end
    for i = 1, GetNumRaidMembers() do
        local n, rank = GetRaidRosterInfo(i)
        if rank == 2 then return n end
    end
    for i = 1, GetNumPartyMembers() do
        if UnitIsPartyLeader("party" .. i) then return UnitName("party" .. i) end
    end
end

-- Ask the SR officer's RaidLeaderHelper to reserve / remove / link FOR YOU. It is
-- handled like your own "?sr" whisper (the name is set by the server), so it can
-- never touch anyone else's reserves.
R.pend = {}
function R:Do(a, id, name, n)
    local to = self:Officer()
    if not to then BA:Print("Join the raid first.") return false end
    if to == UnitName("player") then BA:Print("You run the SR list yourself: use RaidLeaderHelper.") return false end
    local msg = "softres:do:a=" .. a .. (id and (";id=" .. id) or "") .. (name and (";n=" .. name:gsub("[;=:\\]", "")) or "")
        .. (n and (";k=" .. tonumber(n)) or "")
    SendAddonMessage("RLH", msg, "WHISPER", to)
    if id then self.pend[id] = { a = a, t = GetTime() } end
    self.lastAsk = GetTime()
    return true
end

-- Ask for the whole list (the raid leader / assistants with RLH answer by whisper).
function R:AskBoard(quiet)
    if GetNumRaidMembers() == 0 then
        if not quiet then BA:Print("Join the raid first.") end
        return
    end
    if self.askedAt and GetTime() - self.askedAt < 20 then return end
    self.askedAt = GetTime()
    self.pending = {}
    SendAddonMessage("RLH", "softres:brq:v=1", "RAID")
    if not quiet then BA:Print("Asked the raid leader for the soft reserve list.") end
end

-- { itemID = { {name, count} ... } } and the item order (most reserved first)
function R:ByItem()
    local items, order = {}, {}
    for name, ids in pairs(self:Board().players or {}) do
        local count = {}
        for _, id in ipairs(ids) do count[id] = (count[id] or 0) + 1 end
        for id, n in pairs(count) do
            if not items[id] then items[id] = {}; order[#order + 1] = id end
            table.insert(items[id], { name, n })
        end
    end
    for _, list in pairs(items) do table.sort(list, function(a, b) return a[1] < b[1] end) end
    table.sort(order, function(a, b)
        if #items[a] ~= #items[b] then return #items[a] > #items[b] end
        return a < b
    end)
    return items, order
end

function R:ReserversText(id)
    local items = self:ByItem()
    local list = items[id]
    if not list then return nil end
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = e[2] > 1 and (e[1] .. " x" .. e[2]) or e[1] end
    return table.concat(out, ", ")
end

-- the window
local SR_ROWS = 16
function R:ShowBoard()
    local f = self.srWin
    if not f then
        local FONT = "Fonts\\FRIZQT__.TTF"
        f = CreateFrame("Frame", "BastionAssignSR", UIParent)
        f:SetSize(420, 70 + SR_ROWS * 20)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true); f:SetMovable(true); f:SetClampedToScreen(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.bg = f:CreateTexture(nil, "BACKGROUND"); f.bg:SetAllPoints(); f.bg:SetTexture(0.05, 0.05, 0.07, 0.94)
        f.edge = f:CreateTexture(nil, "BORDER"); f.edge:SetPoint("TOPLEFT"); f.edge:SetPoint("TOPRIGHT"); f.edge:SetHeight(2)
        f.edge:SetTexture(1, 0.82, 0.3, 0.95)
        tinsert(UISpecialFrames, "BastionAssignSR")
        f.title = f:CreateFontString(nil, "OVERLAY"); f.title:SetFont(FONT, 13, "OUTLINE")
        f.title:SetPoint("TOPLEFT", 10, -8); f.title:SetTextColor(1, 0.82, 0.3); f.title:SetText("Soft reserves")
        f.sub = f:CreateFontString(nil, "OVERLAY"); f.sub:SetFont(FONT, 10, "")
        f.sub:SetPoint("TOPLEFT", 10, -26); f.sub:SetTextColor(0.7, 0.7, 0.75)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)
        local refresh = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        refresh:SetSize(80, 20); refresh:SetPoint("TOPRIGHT", -30, -6); refresh:SetText("Refresh")
        refresh:SetScript("OnClick", function() R.askedAt = nil; R:AskBoard() end)
        f.mode = "item"
        local swap = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        swap:SetSize(90, 20); swap:SetPoint("RIGHT", refresh, "LEFT", -4, 0); swap:SetText("By player")
        swap:SetScript("OnClick", function(b)
            f.mode = (f.mode == "item") and "player" or "item"
            b:SetText(f.mode == "item" and "By player" or "By item")
            f.offset = 0; R:FillBoard()
        end)
        f.rows = {}
        for i = 1, SR_ROWS do
            local r = CreateFrame("Button", nil, f)
            r:SetSize(400, 19); r:SetPoint("TOPLEFT", 10, -44 - (i - 1) * 20)
            r.hl = r:CreateTexture(nil, "BACKGROUND"); r.hl:SetAllPoints(); r.hl:SetTexture(1, 0.82, 0.2, 0.15)
            r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT")
            r.text = r:CreateFontString(nil, "OVERLAY"); r.text:SetFont(FONT, 11, ""); r.text:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
            r.text:SetWidth(375); r.text:SetJustifyH("LEFT")
            r:SetScript("OnEnter", function(s)
                if not s.itemID then return end
                GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink("item:" .. s.itemID); GameTooltip:Show()
            end)
            r:SetScript("OnLeave", function() GameTooltip:Hide() end)
            f.rows[i] = r
        end
        f.offset = 0
        f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel", function(_, d)
            f.offset = math.max(0, math.min((f.total or 0) - SR_ROWS, (f.offset or 0) - d * 3))
            R:FillBoard()
        end)
        self.srWin = f
    end
    f:Show()
    self:FillBoard()
    self:AskBoard(true)
end

local function itemText(id)
    local name, link, _, _, _, _, _, _, _, tex = GetItemInfo(id)
    if not link then
        -- not cached yet: ask the server; the next refresh shows the name
        GameTooltip:SetOwner(UIParent, "ANCHOR_NONE"); GameTooltip:SetHyperlink("item:" .. id); GameTooltip:Hide()
    end
    return link or ("item " .. id), tex or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function R:FillBoard(f)
    f = f or self.srWin
    if not f then return end
    local b = self:Board()
    local me = UnitName("player")
    local lines = {}
    if f.mode == "item" then
        local items, order = self:ByItem()
        for _, id in ipairs(order) do
            local link, tex = itemText(id)
            local names, mine = {}, false
            for _, e in ipairs(items[id]) do
                names[#names + 1] = e[2] > 1 and (e[1] .. " x" .. e[2]) or e[1]
                if e[1] == me then mine = true end
            end
            lines[#lines + 1] = { id = id, icon = tex, text = link .. "  |cffd8d8e0" .. table.concat(names, ", ") .. "|r", mine = mine }
        end
    else
        local names = {}
        for name in pairs(b.players or {}) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local parts = {}
            for _, id in ipairs(b.players[name]) do parts[#parts + 1] = (itemText(id)) end
            lines[#lines + 1] = { text = "|cffffd25a" .. name .. ":|r " .. table.concat(parts, " "), mine = name == me,
                                  icon = select(2, itemText(b.players[name][1])), id = b.players[name][1] }
        end
    end
    f.total = #lines
    local n = 0 for _ in pairs(b.players or {}) do n = n + 1 end
    if n == 0 then
        f.sub:SetText("Nothing yet. The list comes from the raid leader's RaidLeaderHelper (Refresh asks for it).")
    else
        f.sub:SetText(("%d players, from %s%s. Your reserves are highlighted."):format(n, b.from or "?",
            b.at and (", updated " .. date("%H:%M", b.at)) or ""))
    end
    for i, r in ipairs(f.rows) do
        local l = lines[i + (f.offset or 0)]
        if l then
            r.icon:SetTexture(l.icon); r.text:SetText(l.text); r.itemID = l.id
            if l.mine then r.hl:Show() else r.hl:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
end

-- Who reserved an item, on its tooltip (RaidLeaderHelper users already have this line).
local function addSR(tip)
    if RaidLeaderHelper then return end
    local _, link = tip:GetItem()
    local id = link and tonumber(link:match("item:(%d+)"))
    local who = id and R:ReserversText(id)
    if who then tip:AddLine("Soft reserved by: " .. who, 1, 0.82, 0.35, true) end
end
if GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", addSR)
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", addSR) end
end

-- ask for the list when we log in / reload in a raid, and when we join one
local boardEv = CreateFrame("Frame")
boardEv:RegisterEvent("PLAYER_ENTERING_WORLD")
boardEv:RegisterEvent("RAID_ROSTER_UPDATE")
boardEv:SetScript("OnEvent", function(_, event)
    local inRaid = GetNumRaidMembers() > 0
    if inRaid and (event == "PLAYER_ENTERING_WORLD" or not R.wasInRaid) then R:AskBoard(true) end
    R.wasInRaid = inRaid
end)
