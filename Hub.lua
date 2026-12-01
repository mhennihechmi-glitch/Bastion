-- Bastion: the main window (a click on the minimap button, or /bastion).
-- Four tabs: Plan, Soft reserve, All reserves, Settings.
--
-- Soft reserve: browse ICC and Ruby Sanctum by raid, difficulty and boss (or
-- search), reserve with one click. The request goes to the SR officer's
-- RaidLeaderHelper, which treats it exactly like your own "?sr" whisper: the
-- server sets the sender's name, so nobody can reserve, remove or link for
-- anyone else. Limits, ranks, bonus SR and officer approval stay where they are.

local BA = BastionAssign
local UI = BA.UI
local R = BA.Roll
local H = {}
BA.Hub = H

local FONT = "Fonts\\FRIZQT__.TTF"
local GOLD = { 1, 0.82, 0.3 }
local ICC_ORDER = { "Lord Marrowgar", "Lady Deathwhisper", "Gunship Battle", "Deathbringer Saurfang", "Festergut", "Rotface",
    "Professor Putricide", "Blood Prince Council", "Blood-Queen Lana'thel", "Valithria Dreamwalker", "Sindragosa", "The Lich King", "Trash" }
local SHORT_BOSS = { ["Lord Marrowgar"] = "Marrowgar", ["Lady Deathwhisper"] = "Lady Deathwhisper", ["Deathbringer Saurfang"] = "Saurfang",
    ["Professor Putricide"] = "Putricide", ["Blood Prince Council"] = "Blood Princes", ["Blood-Queen Lana'thel"] = "Blood-Queen",
    ["Valithria Dreamwalker"] = "Valithria" }
local QCOL = { [4] = "a335ee", [5] = "ff8000", [3] = "0070dd" }

-- item id -> name, quality (from the loot list: readable before the item is cached)
BA.LOOT_INFO = {}
for _, raids in pairs(BA.LOOT or {}) do
    for _, bosses in pairs(raids) do
        for _, b in ipairs(bosses) do
            for _, it in ipairs(b[2]) do BA.LOOT_INFO[it[1]] = { name = it[3], q = it[2], boss = b[1] } end
        end
    end
end
-- The SR list (user, 30 Nov): ONE list. Normal and heroic are the same SR (RLH
-- counts them as one item by name), 10 man is not run, Shadowfrost Shards,
-- Primordial Saronite and trash are not reserved. 25 heroic first, then any
-- 25 normal item heroic does not have; the id sent is the heroic one.
BA.SR_SKIP = { ["Shadowfrost Shard"] = true, ["Primordial Saronite"] = true }
BA.SR_LIST = {}
do
    local rank = {}
    for i, n in ipairs(ICC_ORDER) do rank[n] = i end
    for _, raid in ipairs({ "ICC", "RS" }) do
        local out, byBoss = {}, {}
        for _, diff in ipairs({ "25H", "25N" }) do
            for _, b in ipairs((BA.LOOT and BA.LOOT[diff] and BA.LOOT[diff][raid]) or {}) do
                if b[1] ~= "Trash" then
                    local entry = byBoss[b[1]]
                    if not entry then entry = { b[1], {}, seen = {} }; byBoss[b[1]] = entry; out[#out + 1] = entry end
                    for _, it in ipairs(b[2]) do
                        if not BA.SR_SKIP[it[3]] and not entry.seen[it[3]] then
                            entry.seen[it[3]] = true
                            entry[2][#entry[2] + 1] = it
                        end
                    end
                end
            end
        end
        table.sort(out, function(a, b) return (rank[a[1]] or 99) < (rank[b[1]] or 99) end)
        BA.SR_LIST[raid] = out
    end
end

-- ---------- little builders ----------
local function fs(parent, size, flags, r, g, b)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFont(FONT, size, flags or "")
    if r then t:SetTextColor(r, g, b) end
    return t
end
local function tex(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(r, g, b, a)
    return t
end
-- a thin gold frame around a panel
local function border(f, a)
    local function edge(p1, p2, w, h)
        local t = tex(f, "BORDER", GOLD[1], GOLD[2], GOLD[3], a or 0.55)
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1); edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1); edge("TOPRIGHT", "BOTTOMRIGHT", 1)
end
-- flat button: dark, gold on hover, gold when active
local function flat(parent, text, w, h, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 22)
    b.bg = tex(b, "BACKGROUND", 0.14, 0.14, 0.17, 0.95); b.bg:SetAllPoints()
    b.hl = tex(b, "HIGHLIGHT", GOLD[1], GOLD[2], GOLD[3], 0.18); b.hl:SetAllPoints()
    b.line = tex(b, "ARTWORK", GOLD[1], GOLD[2], GOLD[3], 1); b.line:SetPoint("BOTTOMLEFT"); b.line:SetPoint("BOTTOMRIGHT"); b.line:SetHeight(2)
    b.line:Hide()
    b.text = fs(b, size or 11, nil, 0.9, 0.9, 0.92); b.text:SetPoint("CENTER"); b.text:SetText(text)
    function b:SetActive(on)
        if on then self.bg:SetTexture(0.32, 0.25, 0.08, 0.95); self.text:SetTextColor(1, 0.9, 0.55); self.line:Show()
        else self.bg:SetTexture(0.14, 0.14, 0.17, 0.95); self.text:SetTextColor(0.9, 0.9, 0.92); self.line:Hide() end
    end
    function b:SetLabel(t) self.text:SetText(t) end
    function b:SetEnabledLook(on)
        self.off = not on
        self.text:SetAlpha(on and 1 or 0.4)
    end
    b:SetScript("OnEnter", function(s)
        if s.tip then GameTooltip:SetOwner(s, "ANCHOR_TOP"); GameTooltip:AddLine(s.tipTitle or text); GameTooltip:AddLine(s.tip, 0.85, 0.85, 0.9, true); GameTooltip:Show() end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end
local cbN = 0
local function check(parent, label, get, set)
    cbN = cbN + 1
    local name = "BastionHubCheck" .. cbN
    local c = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    local t = _G[name .. "Text"]
    if t then t:SetText(label); t:SetFontObject(GameFontHighlight) end
    c:SetScript("OnShow", function(s) s:SetChecked(get()) end)
    c:SetScript("OnClick", function(s) set(s:GetChecked() and true or false); UI:Refresh() end)
    return c
end

-- ---------- the window ----------
function H:Build()
    if self.f then return self.f end
    local f = CreateFrame("Frame", "BastionHub", UIParent)
    f:SetSize(660, 470)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true); f:SetMovable(true); f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BastionHub")
    local bg = tex(f, "BACKGROUND", 0.05, 0.055, 0.07, 0.97); bg:SetAllPoints()
    border(f, 0.7)
    -- header band with a soft gold glow
    local head = tex(f, "BORDER", 0.16, 0.12, 0.04, 0.9); head:SetPoint("TOPLEFT", 1, -1); head:SetPoint("TOPRIGHT", -1, -1); head:SetHeight(46)
    local glow = f:CreateTexture(nil, "ARTWORK"); glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    glow:SetPoint("TOPLEFT", head, "BOTTOMLEFT"); glow:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT"); glow:SetHeight(1)
    glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.8)
    local icon = f:CreateTexture(nil, "ARTWORK"); icon:SetSize(32, 32); icon:SetPoint("TOPLEFT", 10, -8)
    icon:SetTexture("Interface\\Icons\\INV_Shield_06"); icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local title = fs(f, 20, "OUTLINE", GOLD[1], GOLD[2], GOLD[3]); title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 1); title:SetText("Bastion")
    local sub = fs(f, 10, nil, 0.7, 0.7, 0.75); sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -1)
    sub:SetText("raid companion  " .. BA:VersionLabel()); BA.hubSub = sub
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

    -- tabs
    f.tabs, f.pages = {}, {}
    local names = { { "plan", "Plan" }, { "reserve", "Soft reserve" }, { "all", "All reserves" }, { "settings", "Settings" } }
    for i, t in ipairs(names) do
        local b = flat(f, t[2], 120, 26, 12)
        b:SetPoint("TOPLEFT", 10 + (i - 1) * 124, -54)
        b:SetScript("OnClick", function() H:Show(t[1]) end)
        f.tabs[t[1]] = b
        local page = CreateFrame("Frame", nil, f)
        page:SetPoint("TOPLEFT", 10, -86); page:SetPoint("BOTTOMRIGHT", -10, 10)
        page:Hide()
        f.pages[t[1]] = page
    end
    self.f = f
    self:BuildPlan(f.pages.plan)
    self:BuildReserve(f.pages.reserve)
    self:BuildAll(f.pages.all)
    self:BuildSettings(f.pages.settings)
    f:Hide()
    -- the SR officer's whispered answers ("Reserved ... 1/3") show on the Soft reserve tab
    f:RegisterEvent("CHAT_MSG_WHISPER")
    f:SetScript("OnEvent", function(_, _, msg, sender)
        if sender and sender == R:Officer() and (R.lastAsk and GetTime() - R.lastAsk < 8) then
            H.lastReply = msg
            H:Refresh()
        end
    end)
    -- the "sending ..." marks run out on their own
    f:SetScript("OnUpdate", function(s, el)
        s.acc = (s.acc or 0) + el
        if s.acc < 1 then return end
        s.acc = 0
        local any = false
        for id, p in pairs(R.pend) do if GetTime() - p.t > 6 then R.pend[id] = nil; any = true end end
        if H.refillAt and GetTime() >= H.refillAt then H.refillAt = nil; any = true end
        if any then H:Refresh() end
    end)
    return f
end

function H:Show(tab)
    local f = self:Build()
    tab = tab or BA:DB().hubTab or "plan"
    BA:DB().hubTab = tab
    for k, page in pairs(f.pages) do if k == tab then page:Show() else page:Hide() end end
    for k, b in pairs(f.tabs) do b:SetActive(k == tab) end
    self.tab = tab
    if tab == "reserve" or tab == "all" then
        R:AskBoard(true)
        if not R.me or GetTime() - (R.me.at or 0) > 15 then
            if R:Officer() and R:Officer() ~= UnitName("player") then R:Do("me") end
        end
    end
    f:Show()
    self:Refresh()
end

function H:Toggle(tab)
    local f = self:Build()
    if f:IsShown() and (not tab or tab == self.tab) then f:Hide() else self:Show(tab) end
end

function H:Refresh()
    local f = self.f
    if not f or not f:IsShown() then return end
    if self.tab == "plan" then self:FillPlan()
    elseif self.tab == "reserve" then self:FillReserve()
    elseif self.tab == "all" then R:FillBoard(f.pages.all.list)
    elseif self.tab == "settings" then self:FillSettings() end
end

-- the minimap button and /bastion open this window now
function UI:TogglePanel(tab) H:Toggle(tab) end
function UI:FillPanel() H:Refresh() end

-- ---------- Plan ----------
local PLAN_LINES = 22
function H:BuildPlan(p)
    p.head = fs(p, 14, "OUTLINE", GOLD[1], GOLD[2], GOLD[3]); p.head:SetPoint("TOPLEFT", 4, -2)
    p.sub = fs(p, 10, nil, 0.7, 0.7, 0.75); p.sub:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -3)
    local box = CreateFrame("Frame", nil, p)
    box:SetPoint("TOPLEFT", 0, -38); box:SetPoint("BOTTOMRIGHT", 0, 36)
    tex(box, "BACKGROUND", 0, 0, 0, 0.35):SetAllPoints()
    border(box, 0.25)
    p.lines = {}
    for i = 1, PLAN_LINES do
        local l = fs(box, 11, nil)
        l:SetPoint("TOPLEFT", 8, -6 - (i - 1) * 14); l:SetWidth(620); l:SetJustifyH("LEFT")
        p.lines[i] = l
    end
    p.offset = 0
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, d) p.offset = math.max(0, math.min((p.total or 0) - PLAN_LINES, p.offset - d * 3)); H:FillPlan() end)
    local x = 0
    for _, b in ipairs({
        { "Move the calls window", 160, function() UI:SetUnlocked(not UI.unlocked) end, "Shows the calls window so you can drag it; click again to lock it." },
        { "Print in chat", 110, function() UI:PrintPlan() end },
        { "Test the calls", 120, function() BA:Test() end, "Four pretend calls and a range warning for 20 seconds." },
        { "What reached me", 130, function() BA:Status() end, "Which plan messages reached you, and why any were ignored." },
    }) do
        local btn = flat(p, b[1], b[2], 24)
        btn:SetPoint("BOTTOMLEFT", x, 2); x = x + b[2] + 6
        btn:SetScript("OnClick", b[3]); btn.tip = b[4]
    end
end

function H:FillPlan()
    local p = self.f.pages.plan
    local cid = BA:CurrentBoss()
    local plan = cid and BA:DB().plans[cid]
    local lines = {}
    if not plan then
        p.head:SetText("No plan yet")
        p.sub:SetText("The raid leader pushes the plan before the pull. It shows here and in the calls window.")
    else
        p.head:SetText(BA:BossName(cid) .. ": your part")
        p.sub:SetText(("From %s. %d lines for you."):format(plan.from or "?", #BA:MyRules(cid)))
        for _, sec in ipairs(BA:Sections(cid)) do
            lines[#lines + 1] = "|cffffd25a" .. sec.title .. "|r"
            for _, l in ipairs(sec.lines) do lines[#lines + 1] = "   " .. l end
        end
        if #lines == 0 then lines[1] = "|cff9a9aa0Nothing in this plan has your name in it.|r" end
    end
    p.total = #lines
    for i, l in ipairs(p.lines) do l:SetText(lines[i + p.offset] or "") end
end

-- ---------- Soft reserve ----------
local ITEM_ROWS = 10

function H:BuildReserve(p)
    local db = BA:DB()
    p.raid = db.srRaid or "ICC"
    -- top row: raid, difficulty, search
    p.raidB = {}
    local x = 0
    for _, r in ipairs({ { "ICC", "Icecrown Citadel" }, { "RS", "Ruby Sanctum" } }) do
        local b = flat(p, r[2], r[1] == "ICC" and 116 or 104, 24)
        b:SetPoint("TOPLEFT", x, 0); x = x + b:GetWidth() + 4
        b:SetScript("OnClick", function() p.raid = r[1]; db.srRaid = r[1]; p.boss = 1; p.offset = 0; H:FillReserve() end)
        p.raidB[r[1]] = b
    end
    x = x + 10
    -- help buttons where the difficulty used to be
    local function topB(text, w, fn, tip)
        local b = flat(p, text, w, 24); b:SetPoint("TOPLEFT", x, 0); x = x + w + 4
        b:SetScript("OnClick", fn); b.tip = tip
        return b
    end
    topB("SRs don't match?", 118, function() H:ShowHelp() end, "Fewer SRs than you should have, or they count on the wrong character? A short check list.")
    topB("Use bonus SR", 98, function() H:Bonus() end, "Spend bonus SR tonight for extra reserves.")
    p.note = fs(p, 9, nil, 0.6, 0.6, 0.65); p.note:SetPoint("TOPLEFT", 0, -24)
    p.note:SetText("25 man. Normal and heroic are the same SR.")
    local search = CreateFrame("EditBox", "BastionHubSearch", p, "InputBoxTemplate")
    search:SetSize(146, 22); search:SetPoint("TOPRIGHT", -2, -1); search:SetAutoFocus(false)
    search:SetScript("OnTextChanged", function(s) p.search = (s:GetText() or ""):lower(); p.offset = 0; H:FillReserve() end)
    search:SetScript("OnEscapePressed", function(s) s:SetText(""); s:ClearFocus() end)
    p.searchHint = fs(p, 10, nil, 0.5, 0.5, 0.55); p.searchHint:SetPoint("LEFT", search, "LEFT", 2, 0); p.searchHint:SetText("Search items ...")
    search:SetScript("OnEditFocusGained", function() p.searchHint:Hide() end)
    search:SetScript("OnEditFocusLost", function(s) if (s:GetText() or "") == "" then p.searchHint:Show() end end)
    p.searchBox = search

    -- status band: open/closed, your count, your main
    local band = CreateFrame("Frame", nil, p)
    band:SetPoint("TOPLEFT", 0, -38); band:SetPoint("TOPRIGHT", 0, -38); band:SetHeight(28)
    tex(band, "BACKGROUND", 0.1, 0.1, 0.13, 0.95):SetAllPoints()
    border(band, 0.25)
    p.dot = band:CreateTexture(nil, "ARTWORK"); p.dot:SetSize(10, 10); p.dot:SetPoint("LEFT", 8, 0)
    p.dot:SetTexture("Interface\\Buttons\\WHITE8X8")
    p.status = fs(band, 11, nil); p.status:SetPoint("LEFT", p.dot, "RIGHT", 6, 0)
    local mainB = flat(band, "Link to my main", 120, 22)
    p.mainB = mainB
    mainB:SetPoint("RIGHT", -86, 0)
    mainB:SetScript("OnClick", function() StaticPopup_Show("BASTION_LINK_MAIN") end)
    mainB.tip = "On an alt? Link it to your main so your reserves and bonus SR count on the main. Inside the guild the officer asks you to set rank Alt with your main in the public note; outside the guild an officer approves it."
    local refresh = flat(band, "Refresh", 76, 22)
    refresh:SetPoint("RIGHT", -4, 0)
    refresh:SetScript("OnClick", function() R.askedAt = nil; R:AskBoard(); if R:Officer() then R:Do("me") end end)

    -- left: bosses
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT", 0, -72); left:SetPoint("BOTTOMLEFT", 0, 46); left:SetWidth(150)
    tex(left, "BACKGROUND", 0, 0, 0, 0.3):SetAllPoints()
    border(left, 0.2)
    p.bossB = {}
    for i = 1, 13 do
        local b = flat(left, "", 146, 19, 11)
        b:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 21)
        b:SetScript("OnClick", function() p.boss = i; p.offset = 0; p.searchBox:SetText(""); p.searchBox:ClearFocus(); H:FillReserve() end)
        p.bossB[i] = b
    end
    p.boss = 1

    -- right: items
    local right = CreateFrame("Frame", nil, p)
    right:SetPoint("TOPLEFT", 156, -72); right:SetPoint("BOTTOMRIGHT", 0, 46)
    tex(right, "BACKGROUND", 0, 0, 0, 0.3):SetAllPoints()
    border(right, 0.2)
    p.rows = {}
    for i = 1, ITEM_ROWS do
        local r = CreateFrame("Button", nil, right)
        r:SetSize(476, 24); r:SetPoint("TOPLEFT", 4, -3 - (i - 1) * 25)
        r.bg = tex(r, "BACKGROUND", 1, 1, 1, (i % 2 == 0) and 0.03 or 0); r.bg:SetAllPoints()
        r.mine = tex(r, "BORDER", 0.2, 0.8, 0.3, 0.16); r.mine:SetAllPoints()
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 1, 0); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.name = fs(r, 11, nil); r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 0); r.name:SetWidth(270); r.name:SetJustifyH("LEFT")
        r.info = fs(r, 9, nil, 0.6, 0.6, 0.65); r.info:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, 0); r.info:SetWidth(300); r.info:SetJustifyH("LEFT")
        r.btn = flat(r, "Reserve", 96, 20)
        r.btn:SetPoint("RIGHT", -2, 0)
        r.btn:SetScript("OnClick", function(b) H:ClickItem(r.itemID) end)
        r:SetScript("OnEnter", function(s)
            if not s.itemID then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink("item:" .. s.itemID); GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(s)
            if s.itemID and IsShiftKeyDown() then
                local _, link = GetItemInfo(s.itemID)
                if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            end
        end)
        p.rows[i] = r
    end
    p.offset = 0
    right:EnableMouseWheel(true)
    right:SetScript("OnMouseWheel", function(_, d) p.offset = math.max(0, math.min((p.total or 0) - ITEM_ROWS, p.offset - d * 3)); H:FillReserve() end)
    p.empty = fs(right, 11, nil, 0.6, 0.6, 0.65); p.empty:SetPoint("CENTER")

    -- bottom: your reserves as icons (click one to remove it)
    local mine = CreateFrame("Frame", nil, p)
    mine:SetPoint("BOTTOMLEFT", 0, 0); mine:SetPoint("BOTTOMRIGHT", 0, 0); mine:SetHeight(40)
    tex(mine, "BACKGROUND", 0.1, 0.1, 0.13, 0.95):SetAllPoints()
    border(mine, 0.25)
    local lbl = fs(mine, 11, "OUTLINE", GOLD[1], GOLD[2], GOLD[3]); lbl:SetPoint("LEFT", 8, 0); lbl:SetText("Your reserves")
    p.chips = {}
    for i = 1, 8 do
        local c = CreateFrame("Button", nil, mine)
        c:SetSize(30, 30); c:SetPoint("LEFT", 110 + (i - 1) * 34, 0)
        c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetAllPoints(); c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        c.hl = tex(c, "HIGHLIGHT", 1, 0.3, 0.3, 0.35); c.hl:SetAllPoints()
        c:SetScript("OnEnter", function(s)
            if not s.itemID then return end
            GameTooltip:SetOwner(s, "ANCHOR_TOP"); GameTooltip:SetHyperlink("item:" .. s.itemID)
            GameTooltip:AddLine("Click to remove this reserve", 1, 0.4, 0.4); GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        c:SetScript("OnClick", function(s) if s.itemID then H:Remove(s.itemID) end end)
        p.chips[i] = c
    end
    p.mineNone = fs(mine, 10, nil, 0.6, 0.6, 0.65); p.mineNone:SetPoint("LEFT", 110, 0)
    p.reply = fs(mine, 9, nil, 0.75, 0.85, 1); p.reply:SetPoint("RIGHT", -8, 0); p.reply:SetWidth(250); p.reply:SetJustifyH("RIGHT")
end

-- the items to list now: a boss's, or every match for the search
function H:Items()
    local p = self.f.pages.reserve
    local bosses = BA.SR_LIST[p.raid] or {}
    local out = {}
    if p.search and p.search ~= "" then
        for _, b in ipairs(bosses) do
            for _, it in ipairs(b[2]) do
                if it[3]:lower():find(p.search, 1, true) then out[#out + 1] = { id = it[1], q = it[2], name = it[3], boss = b[1] } end
            end
        end
    else
        local b = bosses[p.boss or 1]
        for _, it in ipairs(b and b[2] or {}) do out[#out + 1] = { id = it[1], q = it[2], name = it[3], boss = b[1] } end
    end
    return out, bosses
end

-- my reserves, from the board (by item name: heroic and normal count as one item)
function H:Mine()
    local me = UnitName("player")
    local ids = (R:Board().players or {})[me] or {}
    return ids
end
local function nameOf(id)
    local i = BA.LOOT_INFO[id]
    return i and i.name or GetItemInfo(id) or ("item " .. id)
end
-- who reserved an item with this name (any difficulty), not counting me
local function othersFor(name)
    local me = UnitName("player")
    local out = {}
    for who, ids in pairs(R:Board().players or {}) do
        if who ~= me then
            local n = 0
            for _, id in ipairs(ids) do if nameOf(id) == name then n = n + 1 end end
            if n > 0 then out[#out + 1] = n > 1 and (who .. " x" .. n) or who end
        end
    end
    table.sort(out)
    return out
end
local SLOT = { INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back", INVTYPE_CHEST = "Chest",
    INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet",
    INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket", INVTYPE_WEAPON = "One-hand", INVTYPE_2HWEAPON = "Two-hand",
    INVTYPE_WEAPONMAINHAND = "Main hand", INVTYPE_WEAPONOFFHAND = "Off hand", INVTYPE_HOLDABLE = "Off hand", INVTYPE_SHIELD = "Shield",
    INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged", INVTYPE_THROWN = "Thrown", INVTYPE_RELIC = "Relic" }

function H:FillReserve()
    local p = self.f.pages.reserve
    local me = UnitName("player")
    local b = R:Board()
    local mine = self:Mine()
    local mineByName = {}
    for _, id in ipairs(mine) do mineByName[nameOf(id)] = (mineByName[nameOf(id)] or 0) + 1 end
    local info = R.me
    local open = b.open
    if info and info.o ~= nil then open = info.o end
    -- status band
    local officer = R:Officer()
    local used = info and info.u or #mine
    local limit = info and info.l
    if not officer then
        p.dot:SetVertexColor(0.5, 0.5, 0.5); p.status:SetText("|cffffd25aJoin the raid first.|r")
    elseif open == false then
        p.dot:SetVertexColor(0.9, 0.25, 0.25)
        p.status:SetText(("|cffff6060SR is closed|r   You: %d%s used   |cff9a9aa0Main:|r %s"):format(used, limit and (" / " .. limit) or "", info and info.m or "this character"))
    else
        p.dot:SetVertexColor(0.25, 0.9, 0.35)
        p.status:SetText(("|cff60ff60SR is open|r   You: %d%s used   |cff9a9aa0Main:|r %s   |cff9a9aa0(%s runs the list)|r"):format(used,
            limit and (" / " .. limit) or "", info and info.m or "this character", officer))
    end
    -- raid / difficulty
    for k, btn in pairs(p.raidB) do btn:SetActive(k == p.raid) end
    -- bosses
    local items, bosses = self:Items()
    for i, btn in ipairs(p.bossB) do
        local bb = bosses[i]
        if bb then
            btn:SetLabel(SHORT_BOSS[bb[1]] or bb[1])
            local n = 0
            for _, it in ipairs(bb[2]) do if mineByName[it[3]] then n = n + 1 end end
            if n > 0 then btn:SetLabel((SHORT_BOSS[bb[1]] or bb[1]) .. "  |cff60ff60(" .. n .. ")|r") end
            btn:SetActive(i == p.boss and not (p.search and p.search ~= ""))
            btn:Show()
        else btn:Hide() end
    end
    -- items
    p.total = #items
    local full = limit and used >= limit
    for i, r in ipairs(p.rows) do
        local it = items[i + (p.offset or 0)]
        if it then
            local _, _, _, _, _, _, _, _, equip, icon = GetItemInfo(it.id)
            if not icon then
                GameTooltip:SetOwner(UIParent, "ANCHOR_NONE"); GameTooltip:SetHyperlink("item:" .. it.id); GameTooltip:Hide()
                H.refillAt = GetTime() + 1           -- the server answers in a moment: draw the row again then
            end
            r.itemID = it.id
            r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            r.name:SetText("|cff" .. (QCOL[it.q] or "ffffff") .. it.name .. "|r")
            local others = othersFor(it.name)
            local bits = {}
            if equip and SLOT[equip] then bits[#bits + 1] = SLOT[equip] end
            if p.search and p.search ~= "" then bits[#bits + 1] = SHORT_BOSS[it.boss] or it.boss end
            bits[#bits + 1] = #others > 0 and ("|cffffd25aReserved by " .. table.concat(others, ", ") .. "|r") or "nobody reserved it yet"
            r.info:SetText(table.concat(bits, "  ·  "))
            local have = mineByName[it.name]
            local pend = R.pend[it.id]
            if pend then
                r.btn:SetLabel("sending ..."); r.btn:SetActive(false); r.btn:SetEnabledLook(false)
            elseif have then
                r.btn:SetLabel(have > 1 and ("|cff60ff60Reserved x" .. have .. "|r") or "|cff60ff60Reserved|r")
                r.btn:SetActive(false); r.btn:SetEnabledLook(true)
                r.btn.tipTitle, r.btn.tip = "Reserved", "Click again to reserve it once more (a second slot = a second roll), or remove it from Your reserves below."
            else
                r.btn:SetLabel("Reserve"); r.btn:SetActive(true)
                r.btn:SetEnabledLook(open ~= false and not full and officer ~= nil)
                r.btn.tipTitle, r.btn.tip = "Reserve", full and "You have used all your reserves. Remove one below first." or nil
            end
            if have then r.mine:Show() else r.mine:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    p.empty:SetText(#items == 0 and (p.search and p.search ~= "" and "No item matches." or "No items.") or "")
    -- your reserves
    for i, c in ipairs(p.chips) do
        local id = mine[i]
        if id then
            local _, _, _, _, _, _, _, _, _, icon = GetItemInfo(id)
            c.itemID = id
            c.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            c:Show()
        else c.itemID = nil; c:Hide() end
    end
    p.mineNone:SetText(#mine == 0 and "Nothing reserved yet: pick a boss and click Reserve." or "")
    p.reply:SetText(self.lastReply and ("|cff9a9aa0" .. (R:Officer() or "") .. ":|r " .. self.lastReply) or "")
end

-- SR open? true / false / nil (not known yet)
function H:Open()
    local b, info = R:Board(), R.me
    if info and info.o ~= nil then return info.o end
    return b.open
end
function H:ClickItem(id)
    local p = self.f.pages.reserve
    if not id or R.pend[id] then return end
    if not R:Officer() then BA:Print("Join the raid first.") return end
    local b = R:Board()
    local info = R.me
    local open = b.open
    if info and info.o ~= nil then open = info.o end
    if open == false then BA:Print("SR is closed: it closes at the first pull.") return end
    if info and info.l and info.u >= info.l then BA:Print("You have used all %d reserves. Remove one first (click it under Your reserves).", info.l) return end
    if R:Do("add", id) then self.lastReply = nil; self:Refresh() end
end
function H:Remove(id)
    if not R:Officer() then BA:Print("Join the raid first.") return end
    if self:Open() == false then BA:Print("SR is closed: nothing can be changed now.") return end
    if R:Do("remove", id) then self.lastReply = nil; self:Refresh() end
end

-- ---------- bonus SR ----------
function H:Bonus()
    if not R:Officer() then BA:Print("Join the raid first.") return end
    R:Do("bonus")                -- the officer whispers how many you have
    StaticPopup_Show("BASTION_BONUS")
end
StaticPopupDialogs["BASTION_BONUS"] = {
    text = "Use bonus SR\n\nHow many bonus SR do you want to spend tonight?\n|cff9a9aa0How many you have comes by whisper from the raid leader (and shows at the bottom of this window).|r",
    button1 = "Spend", button2 = "Cancel", hasEditBox = 1, maxLetters = 2,
    OnShow = function(self) local box = self.editBox or _G[self:GetName() .. "EditBox"]; if box then box:SetText("1") end end,
    OnAccept = function(self)
        local box = self.editBox or _G[self:GetName() .. "EditBox"]
        local n = tonumber(box and box:GetText() or "")
        if n and n >= 1 then R:Do("bonus", nil, nil, math.floor(n)) end
    end,
    EditBoxOnEnterPressed = function(self) local parent = self:GetParent(); StaticPopupDialogs.BASTION_BONUS.OnAccept(parent); parent:Hide() end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

-- ---------- "SRs don't match?": a short check list ----------
function H:ShowHelp()
    local f = self.help
    if not f then
        f = CreateFrame("Frame", "BastionHubHelp", self.f)
        f:SetSize(470, 300); f:SetPoint("CENTER", self.f, "CENTER", 0, -10)
        f:SetFrameStrata("FULLSCREEN_DIALOG"); f:EnableMouse(true)
        tex(f, "BACKGROUND", 0.07, 0.07, 0.09, 0.98):SetAllPoints()
        border(f, 0.8)
        local t = fs(f, 14, "OUTLINE", GOLD[1], GOLD[2], GOLD[3]); t:SetPoint("TOPLEFT", 14, -12); t:SetText("SRs don't match?")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
        f.q = fs(f, 12, nil, 0.95, 0.95, 0.95); f.q:SetPoint("TOPLEFT", 14, -42); f.q:SetWidth(440); f.q:SetJustifyH("LEFT")
        f.a = fs(f, 12, nil, 0.85, 0.9, 1); f.a:SetPoint("TOPLEFT", 14, -110); f.a:SetWidth(440); f.a:SetJustifyH("LEFT")
        f.b1 = flat(f, "", 140, 26, 12); f.b1:SetPoint("TOPLEFT", 14, -72)
        f.b2 = flat(f, "", 140, 26, 12); f.b2:SetPoint("LEFT", f.b1, "RIGHT", 8, 0)
        f.go = flat(f, "Link to my main", 140, 26, 12); f.go:SetPoint("BOTTOMLEFT", 14, 50)
        f.go:SetScript("OnClick", function() f:Hide(); StaticPopup_Show("BASTION_LINK_MAIN") end)
        f.back = flat(f, "Start again", 110, 24); f.back:SetPoint("BOTTOMRIGHT", -14, 50)
        f.back:SetScript("OnClick", function() H:HelpStep(1) end)
        f.foot = fs(f, 11, nil, 1, 0.82, 0.35); f.foot:SetPoint("BOTTOMLEFT", 14, 14); f.foot:SetWidth(440); f.foot:SetJustifyH("LEFT")
        f.foot:SetText("Still need help? DM the raid leader on Discord. Please do not whisper in game: the raid leader gets too many whispers.")
        self.help = f
    end
    self.helpAns = {}
    self:HelpStep(1)
    f:Show()
end

function H:HelpStep(step)
    local f, ans = self.help, self.helpAns
    local inGuild = IsInGuild and IsInGuild()
    local gname, rank
    if GetGuildInfo then gname, rank = GetGuildInfo("player") end     -- not "a and f()": that keeps one value
    f.a:SetText(""); f.go:Hide(); f.b1:Show(); f.b2:Show()
    if step == 1 then
        f.q:SetText("1.  Is this character your MAIN, or an ALT of your main?")
        f.b1:SetLabel("My main"); f.b1:SetScript("OnClick", function() ans.alt = false; H:HelpStep(2) end)
        f.b2:SetLabel("An alt"); f.b2:SetScript("OnClick", function() ans.alt = true; H:HelpStep(2) end)
    elseif step == 2 then
        f.q:SetText("2.  Is this character in the guild?" .. (inGuild and ("  |cff9a9aa0(it looks like yes: <" .. tostring(gname) .. ">, rank " .. tostring(rank) .. ")|r")
            or "  |cff9a9aa0(it looks like no)|r"))
        f.b1:SetLabel("Yes, in the guild"); f.b1:SetScript("OnClick", function() ans.guild = true; H:HelpStep(3) end)
        f.b2:SetLabel("No"); f.b2:SetScript("OnClick", function() ans.guild = false; H:HelpStep(3) end)
    else
        f.b1:Hide(); f.b2:Hide()
        if not ans.guild then
            f.q:SetText(ans.alt and "An alt outside the guild" or "Outside the guild")
            f.a:SetText("Use |cffffd25aLink to my main|r and type your main's name (the character that is in the guild). An officer approves it, then your reserves and bonus SR count on your main.")
            f.go:Show()
        elseif ans.alt then
            f.q:SetText("An alt in the guild")
            f.a:SetText("Is this alt's guild rank |cffffd25aAlt|r, with your main's name in its public note?  For example:  |cffffd25a6.9 BDK, Mainname|r\n\nIf not, ask an officer to set the rank, and put your main's name in the note. Then: is your MAIN character's rank correct? Your main's rank decides how many SRs you get.")
        else
            f.q:SetText("Your main, in the guild")
            f.a:SetText(("Is your rank correct in the guild panel (press J or O)?  Your rank decides how many SRs you get.%s\n\nIf the rank is wrong, ask an officer to fix it."):format(
                rank and ("\n\nYour rank now: |cffffd25a" .. rank .. "|r") or ""))
        end
    end
end

StaticPopupDialogs["BASTION_LINK_MAIN"] = {
    text = "Link this character to your main\n\nType your MAIN's name. Your reserves and bonus SR then count on the main.\n|cff9a9aa0Guild alts: the officer will ask you to set rank Alt with the main in your public note. Outside the guild an officer approves it.|r",
    button1 = "Link", button2 = "Cancel", hasEditBox = 1, maxLetters = 24,
    OnAccept = function(self)
        local box = self.editBox or _G[self:GetName() .. "EditBox"]
        local name = box and box:GetText() or ""
        name = name:gsub("%s", "")
        if name ~= "" then
            name = name:sub(1, 1):upper() .. name:sub(2):lower()
            if R:Do("main", nil, name) then BA:Print("Asked to link this character to %s. The answer comes by whisper.", name) end
        end
    end,
    EditBoxOnEnterPressed = function(self) local parent = self:GetParent(); StaticPopupDialogs.BASTION_LINK_MAIN.OnAccept(parent); parent:Hide() end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

-- ---------- All reserves ----------
function H:BuildAll(p)
    local list = CreateFrame("Frame", nil, p)
    list:SetAllPoints()
    list.sub = fs(list, 11, nil, 0.75, 0.75, 0.8); list.sub:SetPoint("TOPLEFT", 4, -4); list.sub:SetWidth(440); list.sub:SetJustifyH("LEFT")
    list.mode = "item"
    local swap = flat(list, "Show by player", 120, 24); swap:SetPoint("TOPRIGHT", -4, 0)
    swap:SetScript("OnClick", function(b)
        list.mode = (list.mode == "item") and "player" or "item"
        b:SetLabel(list.mode == "item" and "Show by player" or "Show by item")
        list.offset = 0; R:FillBoard(list)
    end)
    local box = CreateFrame("Frame", nil, list)
    box:SetPoint("TOPLEFT", 0, -30); box:SetPoint("BOTTOMRIGHT", 0, 0)
    tex(box, "BACKGROUND", 0, 0, 0, 0.3):SetAllPoints()
    border(box, 0.2)
    list.rows = {}
    for i = 1, 16 do
        local r = CreateFrame("Button", nil, box)
        r:SetSize(620, 20); r:SetPoint("TOPLEFT", 6, -4 - (i - 1) * 21)
        r.hl = tex(r, "BACKGROUND", 0.2, 0.8, 0.3, 0.16); r.hl:SetAllPoints()
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(18, 18); r.icon:SetPoint("LEFT")
        r.text = fs(r, 11, nil); r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0); r.text:SetWidth(590); r.text:SetJustifyH("LEFT")
        r:SetScript("OnEnter", function(s)
            if not s.itemID then return end
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink("item:" .. s.itemID); GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        list.rows[i] = r
    end
    list.offset = 0
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, d) list.offset = math.max(0, math.min((list.total or 0) - 16, list.offset - d * 3)); R:FillBoard(list) end)
    p.list = list
end

-- ---------- Settings ----------
function H:BuildSettings(p)
    local db = BA:DB()
    local y = 0
    local function head(text)
        local h = fs(p, 13, "OUTLINE", GOLD[1], GOLD[2], GOLD[3]); h:SetPoint("TOPLEFT", 4, y); h:SetText(text)
        y = y - 22
    end
    head("How the calls look")
    p.layoutB = {}
    local x = 0
    for _, l in ipairs(UI.LAYOUTS) do
        local name = ({ names = "Names", bars = "Bars", icons = "Icons", compact = "Small" })[l[1]]
        local b = flat(p, name, 100, 26, 12); b:SetPoint("TOPLEFT", x, y); x = x + 104
        b.tip = l[2]
        b:SetScript("OnClick", function() db.layout = l[1]; UI:Refresh(); H:FillSettings() end)
        p.layoutB[l[1]] = b
    end
    y = y - 34
    head("Size")
    p.sizeB = {}
    x = 0
    for _, sc in ipairs({ 0.8, 1, 1.2, 1.5 }) do
        local b = flat(p, math.floor(sc * 100 + 0.5) .. "%", 100, 26, 12); b:SetPoint("TOPLEFT", x, y); x = x + 104
        b:SetScript("OnClick", function() db.scale = sc; UI:Refresh(); H:FillSettings() end)
        p.sizeB[sc] = b
    end
    y = y - 38
    head("Options")
    for _, c in ipairs({
        { "Show my notes before the pull", function() return db.showNotes end, function(v) db.showNotes = v end },
        { "Keep my notes up during the fight", function() return db.notesInCombat end, function(v) db.notesInCombat = v end },
        { "Escape warnings (Defile on you: Blink, Dash, Nitro ...)", function() return db.escape ~= false end, function(v) db.escape = v end },
        { "Raid help squares and warnings (Lady decurse, Putricide HoP)", function() return db.raidHelp end, function(v) db.raidHelp = v end },
        { "Take my weapons off while I am mind controlled", function() return db.weaponsMC end, function(v) db.weaponsMC = v end },
        { "Take plans from the raid leader only", function() return db.leaderOnly end, function(v) db.leaderOnly = v end },
        { "Minimap button", function() return not db.mm.hide end, function(v) db.mm.hide = not v; UI:PlaceMinimap() end },
    }) do
        local cb = check(p, c[1], c[2], c[3]); cb:SetPoint("TOPLEFT", 0, y); y = y - 22
    end
    y = y - 8
    head("Try it")
    x = 0
    for _, b in ipairs({
        { "Test the calls", function() BA:Test() end },
        { "Test a roll", function() BA.Roll:Test() end },
        { "Test 'Defile on you'", function() BA.escLast[72762] = nil; BA:Escape(72762, "test") end },
        { "Who has Bastion", function() BA:Who() end, "Raid leader or assistant: lists who in the raid has Bastion (and which version)." },
    }) do
        local btn = flat(p, b[1], 150, 26); btn:SetPoint("TOPLEFT", x, y); x = x + 154
        btn:SetScript("OnClick", b[2]); btn.tip = b[3]
    end
end

function H:FillSettings()
    local p = self.f.pages.settings
    local db = BA:DB()
    for k, b in pairs(p.layoutB) do b:SetActive(k == (db.layout or "names")) end
    for k, b in pairs(p.sizeB) do b:SetActive(math.abs((db.scale or 1) - k) < 0.01) end
end
