-- Bastion (was Bastion Assignments): the raider side of Raids Logs Report's tactics.
--
-- The raid leader's RLR pushes the boss's plan over the addon channel (prefix
-- RLRPT, "assign" b/r/p/e) and, during the fight, one live cue per step
-- ("assign" c). This addon keeps only what has your name in it:
--   * your notes before the pull (the plan),
--   * your calls in the fight, with a countdown,
--   * warnings the leader's rule asks for (range to the boss, spread).
--   * the master looter's roll window (Roll.lua), for raiders without RLH.
-- It sends nothing, except Pass on a roll and a receipt to whoever pushed a plan.

local BA = CreateFrame("Frame", "BastionEvents")
BastionAssign = BA      -- the old name, used inside the files
Bastion = BA
BA.VERSION = "1.2.2"
BA.PREFIX = "RLRPT"
BA.cues, BA.warns, BA.alerted = {}, {}, {}

-- ---------- the RLR message format (Comm.lua) ----------
local function unescape(s)
    return (s:gsub("\\c", ":"):gsub("\\e", "="):gsub("\\s", ";"):gsub("\\\\", "\\"))
end
function BA.Decode(str)
    local t = {}
    if not str or str == "" then return t end
    for kv in str:gmatch("[^;]+") do
        local k, v = kv:match("^(.-)=(.*)$")
        if k then t[unescape(k)] = unescape(v) end
    end
    return t
end

-- ---------- saved settings ----------
local DEFAULTS = {
    layout = "names",        -- names | bars | icons | compact
    scale = 1,
    showNotes = true,        -- your notes before the pull
    notesInCombat = false,   -- and during the fight too
    leaderOnly = false,      -- take plans from the raid leader only (not assistants)
    raidHelp = true,         -- "DECURSE ON X", "CYCLONE X" (Lady), Fear / Polymorph notes
    smallWarn = false,       -- the warning line small (minimize button on it, /ba small)
    weaponsMC = true,        -- take my weapons off while I am mind controlled, back on after
    weaponsOff = {},         -- [inventory slot] = item link, while they are off (survives a /reload)
    mm = { angle = 215, hide = false },
    plans = {},              -- [boss id] = the last plan received for it
}
function BA:DB()
    if not BastionDB then BastionDB = {} end
    local d = BastionDB
    for k, v in pairs(DEFAULTS) do
        if d[k] == nil then
            if type(v) == "table" then local c = {} for k2, v2 in pairs(v) do c[k2] = v2 end d[k] = c else d[k] = v end
        end
    end
    return d
end

function BA:Print(fmt, ...)
    local msg = select("#", ...) > 0 and fmt:format(...) or fmt
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd25aBastion:|r " .. msg)
end

local function me() return UnitName("player") end
BA.Me = me

-- ---------- bosses ----------
-- Bosses fought as several NPCs, to the id RLR files the plan under.
BA.ALIAS = { [37972] = 37970, [37973] = 37970, [36939] = 37215, [36948] = 37215, [37540] = 37215, [40142] = 39863 }
BA.BOSS_NAMES = {
    [36612] = "Lord Marrowgar", [36855] = "Lady Deathwhisper", [37215] = "Gunship Battle", [37813] = "Deathbringer Saurfang",
    [36626] = "Festergut", [36627] = "Rotface", [36678] = "Professor Putricide", [37970] = "Blood Prince Council",
    [37955] = "Blood-Queen Lana'thel", [36789] = "Valithria Dreamwalker", [36853] = "Sindragosa", [36597] = "The Lich King",
    [39863] = "Halion",
}
function BA.NpcId(guid)
    if type(guid) ~= "string" then return nil end
    local pre = guid:sub(1, 5)
    if pre ~= "0xF13" and pre ~= "0xF15" then return nil end
    return tonumber(guid:sub(9, 12), 16)
end
function BA:Key(cid) return cid and (self.ALIAS[cid] or cid) or nil end
function BA:BossName(cid)
    local p = cid and self:DB().plans[cid]
    return self.BOSS_NAMES[cid or 0] or (p and p.boss) or "this boss"
end

-- The boss whose plan to show: the one you target if there is a plan for it,
-- else the last one a plan or a cue came for.
function BA:CurrentBoss()
    local t = self:Key(self.NpcId(UnitGUID("target")))
    if t and self:DB().plans[t] then return t end
    return self.current
end

-- ---------- who may send ----------
-- Only the raid leader (and assistants, unless "leader only" is ticked). Without
-- this, any raider with RLR could push "everyone Divine Sacrifice now" to all.
function BA:Allowed(sender)
    if not sender then return false, "no sender" end
    if sender == me() then return true end            -- your own RLR (testing as leader)
    local n = GetNumRaidMembers()
    if n == 0 then
        if GetNumPartyMembers() == 0 then return false, "you are not in a group" end
        if self:DB().leaderOnly and not (UnitIsPartyLeader and self:PartyLeaderIs(sender)) then
            return false, "'raid leader only' is ticked and they are not the party leader"
        end
        return true
    end
    for i = 1, n do
        local name, rank = GetRaidRosterInfo(i)
        if name == sender then
            if (rank or 0) >= (self:DB().leaderOnly and 2 or 1) then return true end
            return false, self:DB().leaderOnly and "'raid leader only' is ticked and they are not raid leader" or "they are not raid leader or assistant"
        end
    end
    return false, "they are not in your raid"
end
function BA:PartyLeaderIs(sender)
    for i = 1, GetNumPartyMembers() do
        if UnitName("party" .. i) == sender and UnitIsPartyLeader("party" .. i) then return true end
    end
    return false
end

-- What this addon heard, for /ba status: [sender] = { ok, ignored, why, at }
BA.heard = {}
function BA:Heard(sender, ok, why)
    local h = self.heard[sender] or { ok = 0, ignored = 0 }
    if ok then h.ok = h.ok + 1 else h.ignored = h.ignored + 1; h.why = why end
    h.at = GetTime()
    self.heard[sender] = h
end

-- ---------- receiving a plan ----------
-- A plan arrives as b (begin), r (one per rule), p (people), e (end). Warmane
-- can drop addon messages under load: a lost "b" or "e" used to lose the whole
-- plan in silence. Now every r/p carries the boss and serial (RLR 1.11), a plan
-- with no "e" is kept 8 seconds after its last message, and the leader gets a
-- receipt saying how many rules arrived.
local incoming = {}
BA.incoming = incoming
local function inc_for(p, sender)
    local inc = incoming[sender]
    if inc and inc.s == p.s then return inc end
    if not p.s or not tonumber(p.c) then return nil end           -- older RLR: needs the "b"
    inc = { s = p.s, c = tonumber(p.c), name = nil, rules = {}, phases = nil }
    incoming[sender] = inc
    return inc
end
function BA:OnBegin(p, sender)
    local phases
    if p.ph and p.ph ~= "" then
        phases = {}
        for one in p.ph:gmatch("[^%^]+") do
            local k, title = one:match("^([^~]*)~(.*)$")
            if k then phases[#phases + 1] = { k, title } end
        end
    end
    incoming[sender] = { s = p.s, c = tonumber(p.c), name = p.n, rules = {}, phases = phases, k = tonumber(p.k), last = GetTime() }
    if p.bv then self:SeenVersion(p.bv, sender) end
end
function BA:OnRule(p, sender)
    local inc = inc_for(p, sender)
    if not inc then return end
    inc.last = GetTime()
    local f = {}
    for x in ((p.h or "") .. "~"):gmatch("([^~]*)~") do f[#f + 1] = x end
    local r = {
        ev = f[1], pat = (f[2] and f[2] ~= "") and f[2] or "all", off = tonumber(f[3]) or 0,
        spell = tonumber(f[4]) or 0, aura = tonumber(f[5]), mode = (f[6] and f[6] ~= "") and f[6] or "cycle",
        target = (f[7] and f[7] ~= "") and f[7] or nil, text = (f[8] and f[8] ~= "") and f[8] or nil,
        group = (f[11] and f[11] ~= "") and f[11] or nil, label = (f[12] and f[12] ~= "") and f[12] or f[1],
        warn = (f[13] and f[13] ~= "") and f[13] or nil, people = {},
        phase = (f[14] and f[14] ~= "") and f[14] or nil,
        ready = (f[15] == "1") or nil,
    }
    -- RLR 1.12: a short people list rides in the rule's own message
    if p.d then for who in p.d:gmatch("[^%^]+") do r.people[#r.people + 1] = who end end
    if r.aura == 0 then r.aura = nil end
    inc.rules[tonumber(p.i) or (#inc.rules + 1)] = r
end
function BA:OnPeople(p, sender)
    local inc = inc_for(p, sender)
    if not inc then return end
    inc.last = GetTime()
    local r = inc.rules[tonumber(p.i) or 0]
    if not r then return end
    for who in (p.d or ""):gmatch("[^%^]+") do r.people[#r.people + 1] = who end
end
function BA:OnEnd(p, sender)
    local inc = inc_for(p, sender)
    if not inc then return end
    self:Finish(inc, sender, true)
end

function BA:Finish(inc, sender, ended)
    if incoming[sender] == inc then incoming[sender] = nil end
    if not inc.c then return end
    local rules = {}
    for i = 1, 300 do if inc.rules[i] then rules[#rules + 1] = inc.rules[i] end end
    -- A push replaces everything pushed before: the other bosses' plans, and
    -- any countdown or warning still up from the old plan. Nothing stacks.
    self:DB().plans = { [inc.c] = { name = inc.name, from = sender, at = time(), rules = rules, phases = inc.phases } }
    self.cues, self.warns, self.alerted = {}, {}, {}
    self.current = inc.c
    local n = #self:MyRules(inc.c)
    local lost = ""
    if not ended or (inc.k and #rules < inc.k) then
        lost = (" |cffff9050(got %d of %s rules: some addon messages were lost)|r"):format(#rules, inc.k and tostring(inc.k) or "?")
    end
    if sender ~= me() then
        self:Print("%s plan from %s: %d %s for you.%s Right-click the minimap button for options.", self:BossName(inc.c), sender, n, n == 1 and "line" or "lines", lost)
        -- the receipt: the leader's RLR lists who got the plan
        local msg = ("assign:ack:s=%s;n=%d;k=%s;m=%d;v=%s"):format(tostring(inc.s), #rules, tostring(inc.k or ""), n, self.VERSION)
        SendAddonMessage(self.PREFIX, msg, "WHISPER", sender)
    end
    if self.UI then self.UI:Refresh(true) end
end

-- The rules with your name in them, in the plan's order.
function BA:MyRules(cid)
    local plan = cid and self:DB().plans[cid]
    local out = {}
    if not plan then return out end
    local who = me()
    for _, r in ipairs(plan.rules or {}) do
        for i, w in ipairs(r.people or {}) do
            if w == who then out[#out + 1] = { rule = r, idx = i, n = #r.people } break end
        end
    end
    return out
end

-- ---------- words ----------
function BA.SpellName(id)
    if not id or id == 0 then return nil end
    local n = GetSpellInfo(id)
    return n
end
function BA.SpellIcon(id)
    if not id or id == 0 then return "Interface\\Icons\\INV_Misc_Note_01" end
    local _, _, tex = GetSpellInfo(id)
    return tex or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- ---------- spell icons in the notes, and what each line's spells do (1 Dec) ----------
-- "add icons / spell icons to the text, Devotion Aura with the aura's icon; the boss
-- spells' icons if nothing else; a tooltip when you click it, with a close button".
-- The names come from the game (GetSpellInfo), so they are the client's own words.
-- Player spells: the ones the plans name. Boss spells: [LOG] 27-29 Nov (WatcherData
-- event ids, the rest from the 25H combat log by name).
BA.ICON_SPELLS = {
    -- paladin
    31821, 64205, 10278, 6940, 1038, 1044, 642, 498, 10308, 48785, 48782, 53601, 53563, 48788, 48817, 31884, 20375, 62124,
    48942, 19746, 54043, 32223, 48943, 48945, 48947,
    -- priest
    48066, 6346, 32375, 33206, 47788, 10060, 64843, 64901, 586, 10890, 47585, 53023,
    -- druid
    29166, 22812, 33786, 48441, 48451, 53251, 48477, 53201, 53227, 50334, 61336, 22842, 6795, 2782,
    -- shaman
    32182, 2825, 8143, 16190, 51514, 51886, 57994, 49284,
    -- mage
    45438, 1953, 12826, 42931, 475, 2139, 12472, 12042, 55342, 42914, 55360, 66,
    -- warlock
    11719, 48020, 47883, 6215,
    -- hunter
    34477, 781, 14311, 13809, 49067, 60192, 19801, 5384, 19263, 3045, 49048,
    -- rogue
    57934, 26889, 48659, 31224, 26669, 8643, 8647, 51690, 1766,
    -- warrior / DK
    871, 12323, 12292, 1719, 6552, 355, 47450, 47528, 48792, 48707, 49576, 45524, 42650, 56222,
    -- racial / engineering
    58984, 54861,
    -- more the plans name [LOG]
    1680, 43017, 54646, 49050, 70106, 72026, 72018,
    -- boss spells named in the plans' words [LOG]
    73001, 72798, 70117, 70123, 71237, 70447, 70672, 71623, 70867, 71077, 70337, 72133, 70109, 69558, 69774, 70842,
    72012, 72176,
}
-- the boss spell behind each event (the plans' "ev"), by boss id. [LOG] WatcherData ids
BA.EV_SPELL = {
    [36612] = { bonestorm = 69076, stormend = 69076, spike = 69057, impale = 69065, coldflame = 69138 },
    [36855] = { empower = 70900, dnd = 71001, dominate = 71289, barrier = 70842, frostbolt = 71420, volley = 72905,
                touch = 71204, shade = 72012 },
    [37215] = { belowzero = 69705, bzend = 69705, bladestorm = 69652, battlefury = 69638, rending = 70309 },
    [37813] = { beasts = 72172, scent = 72769, rune = 72410, boiling = 72385, nova = 72378, mark = 72293, frenzy = 72737 },
    [36626] = { inhale = 69165, pungent = 69195, spore = 69278, vilegas = 69240, bloat = 72219, goo = 72550 },
    [36627] = { spray = 69508, infection = 69674, unstable = 69558, explosion = 69839, vilegas = 72272 },
    [36678] = { puddle = 70341, experiment = 70351, ooze = 70447, cloud = 70672, unbound = 70911, intermission = 71617,
                phase2 = 71621, phase3 = 71893, goo = 72295, bomb = 71255, mutplague = 72451 },
    [37970] = { invocation = 70952, empvortex = 72039, vortex = 72037, kinetic = 72053, flame = 71718, empflame = 72040,
                nucleus = 71943 },
    [37955] = { bite = 71726, pact = 71340, swarm = 71264, bloodbolt = 71818, frenzy = 70877, incite = 73070, whirl = 71772 },
    [36789] = { portal = 72483, abom = 70922, suppressers = 70935, skeleton = 70933, laywaste = 69325, manavoid = 71179,
                column = 72020, rage = 71189 },
    [36853] = { unchained = 69762, blistering = 70117, air = 69712, beacon = 70126, frostbomb = 69845, icetomb = 70157,
                buffet = 70127 },
    [36597] = { infest = 70541, defile = 72762, valkyr = 69037, horror = 70372, ghouls = 70358, trap = 73539, plague = 70337,
                enrage = 72143, shockwave = 72149, raging = 69200, winter = 68981, quake = 72262, reaper = 69409, vile = 70498,
                harvest = 68980, fury = 72350 },
}
-- words the plans use that are not a spell's own name (Ice Spheres: their Ice Pulse 69099 [LOG])
BA.ICON_ALIAS = { ["Val'kyr"] = 69037, ["Blood Beasts"] = 72172, ["Blood Beast"] = 72172, ["Shambling Horror"] = 70372,
                  ["Raging Spirit"] = 69200, ["Ice Spheres"] = 69099, ["Shades"] = 72012, ["Vile Spirits"] = 70498,
                  ["Shade"] = 72012, ["Bone Spikes"] = 69057, ["green ooze"] = 70447, ["red ooze"] = 70672, ["Disease"] = 69674,
                  ["Bite"] = 71726, ["Beacon"] = 53563, ["Hands of Protection"] = 10278, ["Zombie"] = 72018, ["Blistering Zombie"] = 72018, ["Unchained"] = 69762,
                  ["Blistering"] = 70117 }

local iconNames
function BA.ResetIconNames() iconNames = nil end
local function buildIconNames()
    iconNames = {}
    local seen = {}
    local function put(name, id)
        local _, _, tex = GetSpellInfo(id)
        if name and tex and #name >= 3 and not seen[name] then seen[name] = true; iconNames[#iconNames + 1] = { name = name, id = id, tex = tex } end
    end
    for _, id in ipairs(BA.ICON_SPELLS) do put((GetSpellInfo(id)), id) end
    for _, evs in pairs(BA.EV_SPELL) do for _, id in pairs(evs) do put((GetSpellInfo(id)), id) end end
    for name, id in pairs(BA.ICON_ALIAS) do put(name, id) end
    -- longest first: "Frostbolt Volley" before "Frostbolt", "Fear Ward" before "Fear"
    table.sort(iconNames, function(a, b) if #a.name ~= #b.name then return #a.name > #b.name end return a.name < b.name end)
end

-- The spells a text names, first time each, in reading order: { {id, s, e, tex} }.
-- Colour codes and icons already in the text are skipped (looked at as blanks).
function BA.SpellsIn(text)
    text = tostring(text or "")
    if text == "" then return {} end
    if not iconNames then buildIconNames() end
    local function blank(c) return (" "):rep(#c) end
    local masked = text:gsub("|c%x%x%x%x%x%x%x%x", blank):gsub("|r", "  "):gsub("|T.-|t", blank)
    local hits, taken = {}, {}
    for _, e in ipairs(iconNames) do
        local from = 1
        while true do
            local s, f = masked:find(e.name, from, true)
            if not s then break end
            local free = not masked:sub(s - 1, s - 1):match("%a") and not masked:sub(f + 1, f + 1):match("%a")
            for i = s, f do if taken[i] then free = false break end end
            if free then
                for i = s, f do taken[i] = true end
                hits[#hits + 1] = { id = e.id, s = s, e = f, tex = e.tex }
                break
            end
            from = f + 1
        end
    end
    table.sort(hits, function(a, b) return a.s < b.s end)
    return hits
end

-- "Aura Mastery (Shadow Resistance Aura)" -> the same words, each spell's icon in front
function BA.Iconize(text, size)
    if not text or text == "" then return text end
    local hits = BA.SpellsIn(text)
    if #hits == 0 then return text end
    local out, pos = {}, 1
    local tag = ":" .. tostring(size or 0) .. "|t"
    for _, h in ipairs(hits) do
        out[#out + 1] = text:sub(pos, h.s - 1)
        out[#out + 1] = "|T" .. h.tex .. tag .. text:sub(h.s, h.e)
        pos = h.e + 1
    end
    out[#out + 1] = text:sub(pos)
    return table.concat(out)
end

-- A rule's spells for its tooltip: yours first (and the aura), the ones its words
-- name, then the boss spell it answers.
function BA:RuleSpells(cid, r)
    local out, seen = {}, {}
    local function put(id)
        id = tonumber(id)
        if id and id > 0 and not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
    put(r.spell)
    if r.spell == 31821 then put(r.aura) end
    for _, h in ipairs(self.SpellsIn(r.text)) do put(h.id) end
    local evs = self.EV_SPELL[self:Key(cid) or cid] or self.EV_SPELL[cid]
    if evs then put(evs[r.ev]) end
    for _, h in ipairs(self.SpellsIn(r.label)) do put(h.id) end
    return out
end

-- "Aura Mastery (Shadow Resistance Aura) on Paladinone - 1st air phase"
function BA:ActionText(r)
    local s = self.SpellName(r.spell)
    if not s then
        s = r.text or "?"
        if r.target then s = s .. " on " .. r.target end
        return s
    end
    if r.text and r.text:lower():find(s:lower(), 1, true) then
        return r.text .. (r.target and (" (on " .. r.target .. ")") or "")
    end
    if r.spell == 31821 and r.aura then
        local au = self.SpellName(r.aura)
        if au then s = s .. " (" .. au .. ")" end
    end
    if r.target then s = s .. " on " .. r.target end
    if r.text then s = s .. " - " .. r.text end
    if r.ready then s = s .. " (then whenever ready)" end
    return s
end

local function ord(n)
    local suf = "th"
    if n % 100 < 11 or n % 100 > 13 then suf = ({ "st", "nd", "rd" })[n % 10] or "th" end
    return n .. suf
end
BA.Ord = ord

-- "all" -> "every", "5n+1" -> "1st, 6th, 11th ...", "2" -> "2nd"
function BA.PatText(pat)
    pat = pat or "all"
    if pat == "all" then return "every" end
    if pat == "odd" then return "every odd" end
    if pat == "even" then return "every even" end
    local parts = {}
    for raw in pat:gmatch("[^,]+") do
        local one = raw:gsub("%s", "")
        local k, r = one:match("^(%d+)n%+?(%-?%d*)$")
        if k then
            k, r = tonumber(k), tonumber(r) or 0
            if r <= 0 then r = r + k end
            parts[#parts + 1] = ("%s, %s, %s ..."):format(ord(r), ord(r + k), ord(r + 2 * k))
        elseif one:match("^%d+$") then parts[#parts + 1] = ord(tonumber(one))
        else
            local a, b = one:match("^(%d+)%-(%d*)$")
            if a then parts[#parts + 1] = (b ~= "" and (ord(tonumber(a)) .. " to " .. ord(tonumber(b))) or (ord(tonumber(a)) .. " onwards"))
            else parts[#parts + 1] = one end
        end
    end
    return table.concat(parts, ", ")
end

local function offText(off)
    off = tonumber(off) or 0
    if off == 0 then return "" end
    local num = (off == math.floor(off)) and tostring(math.abs(off)) or ("%.1f"):format(math.abs(off))
    return off < 0 and (" (" .. num .. "s before)") or (" (" .. num .. "s after)")
end

-- events that start a phase: the phase title already says when
BA.PHASE_EVENTS = { winter = true, quake = true, barrier = true, buffet = true, phase3 = true, intermission = true }

-- One note line, and which part of the night it belongs to.
-- section 1: before the fight, 2: the pull, 3: in the fight
function BA:NoteFor(m)
    local r = m.rule
    local what = self:ActionText(r)
    if r.group then what = "|cffffd25a" .. r.group .. ":|r " .. what end
    -- an order ("in this order", cycles, backups): the names, you marked (30 Nov: "in this
    -- order (empty)" said nothing about who goes first)
    local order = ""
    if (r.mode == "cycle" or r.mode == "auto" or r.mode == "backup") and #(r.people or {}) > 0 then
        local me, names = UnitName("player"), {}
        for i, w in ipairs(r.people) do names[#names + 1] = i .. ". " .. (w == me and ("|cff60ff60" .. w .. " (you)|r") or w) end
        order = " |cff9a9aa0(" .. (r.mode == "backup" and "first, then backups: " or "order: ") .. "|r" .. table.concat(names, ", ") .. "|cff9a9aa0)|r"
    elseif r.mode == "marks" then order = " |cff9a9aa0(your mark: " .. m.idx .. ")|r" end
    -- pairs (Lady): who YOU stand next to
    local mates = self.BuddyOf(r.warn)
    if mates then
        local mine = mates[UnitName("player")]
        if mine then order = order .. " |cff60ff60(you: next to " .. table.concat(mine, " and ") .. ")|r" end
    end
    if r.ev == "info" then return 1, what .. order end
    if r.ev == "pull" then
        if (r.off or 0) < 0 then return 2, ("|cffb0b0b8Before the pull%s:|r %s%s"):format(offText(r.off), what, order) end
        return 2, ("|cffb0b0b8Pull%s:|r %s%s"):format(offText(r.off), what, order)
    end
    -- inside a phase heading, "Remorseless Winter 1st:" only repeats the heading
    if r.phase and self.PHASE_EVENTS[r.ev] then
        local o = offText(r.off)
        if o == "" then return 3, what .. order end
        return 3, ("|cffb0b0b8%s:|r %s%s"):format((o:gsub("^ %((.*)%)$", "%1")), what, order)
    end
    local when = self.PatText(r.pat)
    local label = r.label or r.ev
    local head = (when == "every") and label or (label .. " " .. when)
    return 3, ("|cffb0b0b8%s%s:|r %s%s"):format(head, offText(r.off), what, order)
end

-- Your notes in sections: { { title, lines }, ... }. Without phases: before
-- the fight, the pull, in the fight. With phases (the Lich King's 1, 1.5, 2,
-- 2.5, 3): before the fight, the pull, then each phase in order; a rule in two
-- phases ("1 2") is listed under both.
BA.PLAIN_TITLES = { "Before the fight", "The pull", "In the fight" }
function BA:Sections(cid)
    local plan = cid and self:DB().plans[cid]
    local out, byKey = {}, {}
    local function sec(key, title)
        if not byKey[key] then byKey[key] = { title = title, lines = {}, spells = {} }; out[#out + 1] = byKey[key] end
        return byKey[key]
    end
    local phases = plan and plan.phases
    -- fixed order: the plain sections first, then the phases as the plan lists them
    sec("s1", self.PLAIN_TITLES[1]); sec("s2", self.PLAIN_TITLES[2])
    if phases then
        sec("s3", "Whole fight")
        for _, ph in ipairs(phases) do sec("p" .. ph[1], ph[2]) end
    else
        sec("s3", self.PLAIN_TITLES[3])
    end
    for _, m in ipairs(self:MyRules(cid)) do
        local s, line = self:NoteFor(m)
        local keys = {}
        if phases and m.rule.phase then
            for k in m.rule.phase:gmatch("%S+") do if byKey["p" .. k] then keys[#keys + 1] = "p" .. k end end
        end
        if #keys == 0 then keys = { "s" .. s } end
        local spells = self:RuleSpells(cid, m.rule)
        for _, k in ipairs(keys) do
            local l = byKey[k].lines
            l[#l + 1] = line
            byKey[k].spells[#l] = spells          -- 1 Dec: the line's spells, for its tooltip
        end
    end
    local kept = {}
    for _, x in ipairs(out) do if #x.lines > 0 then kept[#kept + 1] = x end end
    return kept
end

-- the three plain sections as lists (kept for /ba plan and the tests)
-- "buddy:Druidone.Priestone,Druidtwo.Priestone:0" -> { Druidone = {Priestone}, Priestone = {Druidone, Druidtwo}, ... }
function BA.BuddyOf(warn)
    local list = warn and warn:match("^buddy:([^:]*)")
    if not list then return nil end
    local out = {}
    local function add(a, b)
        out[a] = out[a] or {}
        for _, x in ipairs(out[a]) do if x == b then return end end
        table.insert(out[a], b)
    end
    for a, b in list:gmatch("([^,%.]+)%.([^,]+)") do add(a, b); add(b, a) end
    return out
end
-- my partners on the current boss, and the boss's id
function BA:MyBuddies()
    local cid = self:CurrentBoss()
    if not cid then return nil end
    for _, m in ipairs(self:MyRules(cid)) do
        local mates = self.BuddyOf(m.rule.warn)
        if mates and mates[me()] then return mates[me()], cid end
    end
end

function BA:Notes(cid)
    local secs = { {}, {}, {} }
    for _, m in ipairs(self:MyRules(cid)) do
        local s, line = self:NoteFor(m)
        secs[s][#secs[s] + 1] = line
    end
    return secs
end

-- ---------- live cues ----------
function BA:OnCue(p, sender)
    local cid = tonumber(p.b)
    local plan = cid and self:DB().plans[cid]
    -- cues only from whoever pushed this boss's plan: two raid assistants with
    -- RLR would otherwise both count down every step
    if plan and plan.from and plan.from ~= sender and sender ~= me() then return end
    local who, mine, mark = me(), false, nil
    for nm in (p.n or ""):gmatch("[^%^]+") do
        local n, mk = nm:match("^([^%*]+)%*?(%d*)$")
        if n == who then mine = true; mark = tonumber(mk) end
    end
    if not mine or not p.k then return end
    local eta = tonumber(p.t) or 0
    local c = self.cues[p.k] or {}
    c.key, c.cid, c.at, c.window = p.k, cid, GetTime() + eta, tonumber(p.w) or 6
    c.spell, c.aura, c.x, c.h, c.g, c.l, c.q, c.mark, c.from = tonumber(p.s), tonumber(p.a), p.x, p.h, p.g, p.l, p.q, mark, sender
    if c.h == "" then c.h = nil end
    self.cues[p.k] = c
    self.current = cid or self.current
    if p.r and not c.armed then
        c.armed = true
        self:ArmWarning(c, p.r)
    end
    c.noBig = p.r and (p.r:find("^pulse") or p.r:find("^arrow") or p.r:find("^clear") or p.r:find("^onclass")) and true or nil
    -- "swap back your seal" / "DPS HUNTER SPIKE" may not come at all: no 3-second sound
    c.noSound = p.r and (p.r:find("^clear") or p.r:find("^onclass")) and true or nil
end

-- "Whenever ready" (MD on the tank on Marrowgar): while the boss is engaged, a
-- GO row for each of your ready rules whose spell is off YOUR cooldown, until you
-- use it. No sound and no big text: it would go off every 30 seconds.
function BA:ReadyRows(now)
    local out = {}
    if not UnitAffectingCombat("player") then return out end
    local cid = self:CurrentBoss()
    if not cid then return out end
    local u = self:FindBoss(cid)
    if not (u and UnitAffectingCombat(u)) then return out end            -- the boss itself, not trash
    for _, m in ipairs(self:MyRules(cid)) do
        local r = m.rule
        local name = r.ready and r.spell and r.spell > 0 and GetSpellInfo(r.spell)
        if name then
            local start, dur = GetSpellCooldown(name)
            local off = start and (start == 0 or start + (dur or 0) - GetTime() <= 1.6)
            local usable = not IsUsableSpell or IsUsableSpell(name)
            if off and usable then
                out[#out + 1] = { key = "ready:" .. r.spell, at = now, window = 1, ready = true, spell = r.spell, cid = cid,
                                  h = name, g = r.target, q = r.group, l = "whenever ready",
                                  x = name .. (r.target and (" on " .. r.target) or "") }
            end
        end
    end
    return out
end

-- Cues sorted by time left, the old ones dropped (GO stays up 3 seconds).
function BA:LiveCues(now)
    local out = {}
    for k, c in pairs(self.cues) do
        local left = c.at - now
        if left < -3 then self.cues[k] = nil
        else out[#out + 1] = c end
    end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end

-- Your call: the raid warning sound at 3 seconds, the big text at zero. Your own
-- RLR already does this for its rows when you are the one pushing.
function BA:Alert(c, now)
    if c.ready then return end                                  -- "whenever ready" rows stay quiet
    if c.from == me() and RaidsLogsReport then return end
    local left = c.at - now
    local st = self.alerted[c.key] or {}
    if not st.sound and left <= 3 then
        st.sound = true
        if c.noSound then self.alerted[c.key] = st return end
        PlaySound("RaidWarning")
    end
    if not st.big and left <= 0.3 then
        st.big = true
        if c.noBig then self.alerted[c.key] = st return end
        local msg = (c.spell and self.SpellName(c.spell) or c.x or "GO"):upper() .. ((c.spell and " NOW") or "")
        if c.spell == 31821 and c.aura and self.SpellName(c.aura) then msg = msg .. " (" .. self.SpellName(c.aura):upper() .. ")" end
        if c.g then msg = msg .. " ON " .. c.g:upper() end
        if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
            RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
        end
    end
    self.alerted[c.key] = st
end

-- ---------- warnings ----------
-- "range:15:33": be within 15 yards of the boss, for 33s from the call.
-- "spread:10:6": nobody within about 10 yards of you, for 6s from the call.
-- kinds: range:<yards>  spread:<yards>  pulse:<spellId> (that spell's icon beating,
-- with the call's text)  arrow:<CLASS> (an arrow to the nearest raider of that
-- class, with the call's text). <dur> = seconds from the call.
function BA:ArmWarning(c, spec)
    local kind, arg, dur = spec:match("^(%a+):([^:]+):([%d%.]+)$")
    if not kind then return end
    self.warns[c.key] = { kind = kind, arg = arg, yards = tonumber(arg), from = c.at, to = c.at + tonumber(dur), cid = c.cid,
                          text = (c.x or c.h or ""):upper() }
end

-- Hostile range by item, the way LibRangeCheck-2.0 does it on 3.3.5
-- (IsItemInRange works for an item you do not own once its info is cached).
BA.HARM_ITEMS = { { 5, 37727 }, { 8, 34368 }, { 10, 32321 }, { 15, 33069 }, { 20, 10645 }, { 25, 24268 },
                  { 30, 835 }, { 35, 24269 }, { 40, 28767 } }
function BA:CacheItems()
    for _, it in ipairs(self.HARM_ITEMS) do GetItemInfo(it[2]) end
    -- the 15-yard friendly check needs the bandage's item info: ask the server for it once
    if not GetItemInfo(self.FRIEND_15) and GameTooltip and GameTooltip.SetHyperlink then
        GameTooltip:SetOwner(UIParent, "ANCHOR_NONE"); GameTooltip:SetHyperlink("item:" .. self.FRIEND_15); GameTooltip:Hide()
    end
end

-- true: within `yards`; false: further; nil: cannot tell
function BA:InRange(unit, yards)
    local item
    for _, it in ipairs(self.HARM_ITEMS) do if it[1] <= yards then item = it[2] end end
    if item and IsItemInRange then
        local r = IsItemInRange(item, unit)
        if r == 1 or r == true then return true end
        if r == 0 or r == false then return false end
    end
    -- item info not cached yet: 11 yards (trade) and 28 (follow) still say something
    if CheckInteractDistance(unit, 2) then return yards >= 11 or nil end
    if not CheckInteractDistance(unit, 4) then return false end
    return nil
end

local BOSS_UNITS = { "boss1", "boss2", "boss3", "boss4", "target", "focus", "mouseover", "targettarget" }
function BA:FindBoss(cid)
    local function hit(u) return UnitExists(u) and self:Key(self.NpcId(UnitGUID(u))) == cid and not UnitIsDead(u) end
    for _, u in ipairs(BOSS_UNITS) do if hit(u) then return u end end
    for i = 1, GetNumRaidMembers() do
        local u = "raid" .. i .. "target"
        if hit(u) then return u end
    end
end

-- Is this raider within `yards` of you? 15: a bandage's range (IsItemInRange works on
-- friendly units, the way LibRangeCheck does it: Heavy Frostweave Bandage 34722, 15 yd);
-- 11: trade range; 10: duel range. Falls back to 11 while the bandage is not cached.
BA.FRIEND_15 = 34722
function BA:FriendNear(u, yards)
    -- DBM's /range measures exact yards from map positions: use it when it is there
    local rc = DBM and DBM.RangeCheck
    if rc and rc.GetDistance then
        local ok, d = pcall(rc.GetDistance, rc, u)
        if ok and type(d) == "number" and d < 1000 then return d <= yards end
    end
    if yards >= 15 and IsItemInRange then
        local r = IsItemInRange(self.FRIEND_15, u)
        if r == 1 or r == true then return true end
        if r == 0 or r == false then return false end
    end
    if yards >= 11 then return CheckInteractDistance(u, 2) and true or false end
    return CheckInteractDistance(u, 3) and true or false
end

-- How many raiders stand within about 10 yards of you (CheckInteractDistance 3, duel range 9.9).
function BA:Crowd()
    local n = 0
    for i = 1, GetNumRaidMembers() do
        local u = "raid" .. i
        if not UnitIsUnit(u, "player") and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and CheckInteractDistance(u, 3) then n = n + 1 end
    end
    return n
end

-- Debuff warnings from the plan itself (no leader needed): a rule with
-- warn = "aura:Swarming Shadows" shows its own line in big letters while you
-- have that debuff, in combat. "@hp>35" / "@hp<35": only while the boss's
-- health is above / below that (Sindragosa's phase 1).
function BA:AuraWarning()
    if not UnitAffectingCombat("player") then return nil end
    local cid = self:CurrentBoss()
    if not cid then return nil end
    for _, m in ipairs(self:MyRules(cid)) do
        local w = m.rule.warn
        -- (not "w and w:match()": that keeps only the first capture and lost the @hp part)
        local name, rest
        if w then name, rest = w:match("^aura:([^:@]+)(.*)$") end
        if name and UnitDebuff("player", name) then
            local ok = true
            local op, pct = (rest or ""):match("@hp([<>])(%d+)")
            if op then
                local u = self:FindBoss(cid)
                if not u then ok = false
                else
                    local hp = 100 * UnitHealth(u) / math.max(1, UnitHealthMax(u))
                    ok = (op == ">" and hp > tonumber(pct)) or (op == "<" and hp < tonumber(pct))
                end
            end
            if ok then return (m.rule.text or name):upper() end
        end
    end
end

-- warn = "bossmana:10": once per fight, when the boss's mana drops to 10% or less, your
-- spell's icon beats with the line's words (1 Dec, Lady: "the shield is DPS dependent,
-- make the mana combo when her mana is 10%": Mana Barrier eats her mana, phase 2 at 0)
BA.manaFired = {}
function BA:BossManaWarning(now)
    if not UnitAffectingCombat("player") then return end
    local cid = self:CurrentBoss()
    if not cid then return end
    for i, m in ipairs(self:MyRules(cid)) do
        local w = m.rule.warn
        local pct
        if w then pct = tonumber(w:match("^bossmana:(%d+)") or "") end
        local key = cid .. ":" .. i
        if pct and not self.manaFired[key] then
            local u = self:FindBoss(cid)
            local max = u and (UnitPowerMax and UnitPowerMax(u, 0) or UnitManaMax(u)) or 0
            if u and max > 0 then
                local cur = UnitPower and UnitPower(u, 0) or UnitMana(u)
                if cur / max <= pct / 100 then
                    self.manaFired[key] = true
                    local sp = tonumber(m.rule.spell) or 0
                    local words = ((sp > 0 and self.SpellName(sp)) or "MANA COMBO"):upper() .. " NOW"
                    PlaySound("RaidWarning")
                    self:Pulse({ kind = "pulse", arg = tostring(sp), to = now + 5,
                                 text = words .. (" (BOSS AT %d%% MANA)"):format(math.floor(100 * cur / max + 0.5)) })
                end
            end
        end
    end
end

-- ---------- Lady: decurse and mind control (1 Dec) ----------
-- "DECURSE ON X" for whoever can remove a curse (Mage / Druid Remove Curse, Resto Shaman
-- Cleanse Spirit: the spell must be in your spellbook), gone once they are decursed;
-- "CYCLONE X" beating for every druid while someone is mind controlled (gone once they
-- are Cycloned, Polymorphed or free); priests and mages get a small note they can
-- Fear / Polymorph them. Ids [LOG 27-28 Nov]: Curse of Torpor 71237 (Cult Adherent),
-- Dominate Mind 71289 (Lady), Remove Curse 2782 / 475, Cleanse Spirit 51886, Cyclone 33786.
BA.CURSE = "Curse of Torpor"
BA.MC = "Dominate Mind"
BA.DECURSE_SPELLS = { "Remove Curse", "Cleanse Spirit" }
BA.CC_ON_MC = { "Cyclone", "Polymorph", "Hex", "Psychic Scream", "Fear" }
BA.mcNoted = {}
local function groupUnits()
    local out = {}
    local n = GetNumRaidMembers()
    if n > 0 then for i = 1, n do out[#out + 1] = "raid" .. i end
    else
        out[1] = "player"
        for i = 1, GetNumPartyMembers() do out[#out + 1] = "party" .. i end
    end
    return out
end
function BA:CanDecurse()
    for _, sp in ipairs(self.DECURSE_SPELLS) do if GetSpellInfo(sp) then return sp end end
end
-- text, icon for the big warning (or nil)
function BA:RaidHelp(now)
    if not self:DB().raidHelp then return nil end
    local _, cls = UnitClass("player")
    if cls == "PALADIN" and self.sacBeat and self:CurrentBoss() == self.LANA then
        local _, _, tex = GetSpellInfo(6940)
        return "HAND OF SACRIFICE ON " .. self.sacBeat:upper() .. " (SWARMING SHADOWS)", tex or "Interface\\Icons\\Spell_Holy_SealOfSacrifice"
    end
    if cls == "PALADIN" and self.ppBeat and self:CurrentBoss() == self.PP then
        local _, _, tex = GetSpellInfo(10278)
        return "HAND OF PROTECTION ON " .. self.ppBeat:upper() .. " (GREEN OOZE CLOSE)", tex or "Interface\\Icons\\Spell_Holy_SealOfProtection"
    end
    local cursed, mcd = {}, {}
    local held = {}
    for _, u in ipairs(groupUnits()) do
        if UnitExists(u) and not UnitIsDeadOrGhost(u) then
            local name = UnitName(u) or "?"
            if UnitDebuff(u, self.CURSE) then cursed[#cursed + 1] = name:upper() end
            if UnitDebuff(u, self.MC) and not UnitIsUnit(u, "player") and name ~= me() then
                held[name] = true
                local cc = false
                for _, d in ipairs(self.CC_ON_MC) do if UnitDebuff(u, d) then cc = true break end end
                if not cc then mcd[#mcd + 1] = name end
                -- priests / mages: a small note once per mind control
                if not self.mcNoted[name] and (cls == "PRIEST" or cls == "MAGE") then
                    self.mcNoted[name] = true
                    local msg = cls == "MAGE" and ("You can Polymorph %s (mind controlled)") or ("You can Fear %s (Psychic Scream, within 8 yards)")
                    if UIErrorsFrame then UIErrorsFrame:AddMessage(msg:format(name), 1, 0.82, 0.25, 1, 5) end
                end
            end
        end
    end
    for name in pairs(self.mcNoted) do if not held[name] then self.mcNoted[name] = nil end end
    if cls == "DRUID" and #mcd > 0 then
        local _, _, tex = GetSpellInfo(33786)
        return "CYCLONE " .. table.concat(mcd, ", "):upper() .. " (MIND CONTROLLED)", tex or "Interface\\Icons\\Spell_Nature_EarthBind"
    end
    if #cursed > 0 and self:CanDecurse() then
        local _, _, tex = GetSpellInfo(71237)
        local who = table.concat(cursed, ", ", 1, math.min(3, #cursed)) .. (#cursed > 3 and (" +" .. (#cursed - 3)) or "")
        return "DECURSE ON " .. who, tex or "Interface\\Icons\\Spell_Shadow_AbominationExplosion"
    end
end

-- Lady's decurse squares: for raiders who can remove a curse, while the Lady plan is the
-- current one (the leader pushed it, or you target her). Raid order by group, so the
-- squares match the raid frames. Right click: Polymorph (mage) / Cyclone (druid) / Hex (shaman, 51514).
BA.LADY = 36855
function BA:DecTick(now)
    local ui = self.UI
    if not (ui and ui.UpdateDecBar) then return end
    local t = self.decTest
    if t and now >= t.untilT then
        self.decTest = nil; t = nil
        if ui.decbar then ui.decbar.key = nil end
        self:Print("Decurse squares test finished.")
    end
    local left = self:CanDecurse()
    local _, cls = UnitClass("player")
    local right = (cls == "MAGE" and (GetSpellInfo("Polymorph") or "Polymorph")) or (cls == "DRUID" and (GetSpellInfo("Cyclone") or "Cyclone"))
                  or (cls == "SHAMAN" and (GetSpellInfo("Hex") or "Hex")) or nil
    if t then left = left or "Remove Curse" end
    local boss = self:CurrentBoss()
    -- 1 Dec, Putricide: every paladin, left click Hand of Protection, right click Hand of Sacrifice
    local pp = cls == "PALADIN" and boss == self.PP and self:DB().raidHelp and not t
    if pp then
        left = GetSpellInfo(10278) or "Hand of Protection"
        right = GetSpellInfo(6940) or "Hand of Sacrifice"
    end
    -- 1 Dec, Lana'thel: Rets only, left click Hand of Sacrifice, right click Flash of Light
    local lana = cls == "PALADIN" and boss == self.LANA and self:DB().raidHelp and not t and self:IsRet()
    if lana then
        left = GetSpellInfo(6940) or "Hand of Sacrifice"
        right = GetSpellInfo(48785) or "Flash of Light"
    end
    local on = t or pp or lana or (self:DB().raidHelp and left and boss == self.LADY)
    if not on then ui:UpdateDecBar(nil) return end
    -- the raid, by group (party / solo for the test)
    local rows = {}
    local n = GetNumRaidMembers()
    if n > 0 then
        for i = 1, n do
            local name, _, sub = GetRaidRosterInfo(i)
            if name then rows[#rows + 1] = { name = name, sub = sub or 9, i = i } end
        end
        table.sort(rows, function(a, b) if a.sub ~= b.sub then return a.sub < b.sub end return a.i < b.i end)
    else
        rows[1] = { name = me() }
        for i = 1, GetNumPartyMembers() do local pn = UnitName("party" .. i); if pn then rows[#rows + 1] = { name = pn } end end
    end
    local names, cursed, mcd = {}, {}, {}
    for _, r in ipairs(rows) do
        names[#names + 1] = r.name
        if #names >= 25 then break end
    end
    if t then
        local k = math.floor((now - t.start) / 3)
        cursed[names[k % #names + 1]] = true
        if #names > 1 then mcd[names[(k + 1) % #names + 1]] = true end
    elseif pp then
        local who = self:PPHopTarget(now)
        self.ppBeat = who
        if who then cursed[who] = true end
    elseif lana then
        local who = self:LanaSacTarget(now)
        self.sacBeat = who
        if who then cursed[who] = true end
    else
        for _, nm in ipairs(names) do
            local u = self.UnitOf(nm)
            if u then
                if UnitDebuff(u, self.CURSE) then cursed[nm] = true end
                if UnitDebuff(u, self.MC) then mcd[nm] = true end
            end
        end
    end
    ui:UpdateDecBar(names, cursed, mcd, { left = left, right = right })
end

-- ---------- Professor Putricide (1 Dec) ----------
-- The plan gives each raider a rule with warn "pp:<flags>" (table, soak, yell, dps, early);
-- Bastion reads the combat log itself. [LOG 28 Nov 25H]: Volatile Experiment 72843 cast,
-- Ooze Variable 74118 / Gas Variable 74119 2.5 s later, Volatile Ooze Adhesive 72838 on its
-- target ~8 s after that, Ooze Eruption 72625 on everyone near ~10 s later, then a new target.
-- By name, so every difficulty's id works.
BA.PP = 36678
BA.OOZE_NPC = 37697
BA.pp = {}
BA.ozHeard = {}
BA.SOAK_YELL = "I AM AN SELFISH-IDIOT I DID NOT SOAK"
BA.DROP_BUFFS = { "Divine Shield", "Ice Block", "Feign Death", "Fade", "Vanish", "Shadowmeld", "Hand of Protection" }
BA.DROP_CASTS = { [642] = true, [45438] = true, [5384] = true, [586] = true, [26889] = true, [58984] = true, [1953] = true,
                  ["Divine Shield"] = true, ["Ice Block"] = true, ["Feign Death"] = true, ["Fade"] = true, ["Vanish"] = true,
                  ["Shadowmeld"] = true, ["Blink"] = true }
function BA:PPFlags()
    local f = {}
    for _, m in ipairs(self:MyRules(self.PP)) do
        local w = m.rule.warn
        local list
        if w then list = w:match("^pp:([^:]+)") end
        if list then for x in list:gmatch("[^,]+") do f[x] = true end end
    end
    return f
end
local function anyVariable()
    for i = 1, GetNumRaidMembers() do
        local u = "raid" .. i
        if UnitDebuff(u, "Ooze Variable") or UnitDebuff(u, "Gas Variable") then return true end
    end
    return UnitDebuff("player", "Ooze Variable") or UnitDebuff("player", "Gas Variable")
end
function BA:PPCall(text, icon, secs)
    PlaySound("RaidWarning")
    self:Pulse({ kind = "pulse", arg = tostring(icon), to = GetTime() + (secs or 3), text = text })
end
-- "DPS THE GREEN / RED OOZE" by your Variable, once per Volatile Experiment
function BA:PPDpsCall()
    local p = self.pp
    if p.dpsShown or not p.volatile then return end
    if UnitDebuff("player", "Ooze Variable") then
        p.dpsShown = true; self:PPCall("DPS THE GREEN OOZE (OOZE VARIABLE)", 70447, 4)
    elseif UnitDebuff("player", "Gas Variable") then
        p.dpsShown = true; self:PPCall("DPS THE RED OOZE (GAS VARIABLE)", 70672, 4)
    end
end
function BA:OnPPLog(ev, srcName, dstName, spellId, spellName, now)
    local p = self.pp
    local flags = self:PPFlags()
    if ev == "SPELL_CAST_START" and (spellName == "Unstable Experiment" or spellName == "Volatile Experiment") then
        if flags.table then self:PPCall("GET CLOSER TO THE TABLE", 70351, 3) end
        if spellName == "Volatile Experiment" then p.volatile, p.dpsShown = now, false end
    elseif ev == "SPELL_AURA_APPLIED" and (spellName == "Ooze Variable" or spellName == "Gas Variable") and dstName == me() then
        -- ranged stand near red: they get theirs at once
        if flags.dps and flags.early and spellName == "Gas Variable" and p.volatile and not p.dpsShown then
            p.dpsShown = true; self:PPCall("DPS THE RED OOZE (GAS VARIABLE)", 70672, 4)
        end
    elseif ev == "SPELL_AURA_APPLIED" and spellName == "Volatile Ooze Adhesive" and dstName then
        p.adh = { name = dstName, at = now }
        local dpsDue = flags.dps and p.volatile and now - p.volatile < 25 and not p.dpsShown
        if dstName ~= me() and flags.soak and not UnitDebuff("player", "Gaseous Bloat") and not UnitIsDeadOrGhost("player")
           and (not anyVariable() or UnitDebuff("player", "Ooze Variable")) then
            -- one warning: the soak with the arrow (and, after Volatile Experiment, which ooze to DPS)
            local extra = ""
            if dpsDue and UnitDebuff("player", "Ooze Variable") then extra = " (DPS THE GREEN OOZE)"; p.dpsShown = true end
            local u = self.UnitOf(dstName)
            PlaySound("RaidWarning")
            self.esc = { text = "HELP SOAK ON " .. dstName:upper() .. ": GIVE YOUR BACK TO THE WALL" .. extra, how = dstName:upper(),
                         untilT = now + 12, start = now, arrowTo = u, id = "soak", who = dstName }
            if self.UI and self.UI.ShowEscape then self.UI:ShowEscape(self.esc) end
        elseif dpsDue then
            self:PPDpsCall()
        end
        if dstName == me() then
            -- tell the paladins I have Bastion: they wait for my "20 yards" instead of guessing
            p.ozSent = nil
            if SendAddonMessage and GetNumRaidMembers() > 0 then SendAddonMessage(self.PREFIX, "assign:oz:n=" .. me() .. ";s=0", "RAID") end
        end
    elseif ev == "SPELL_AURA_APPLIED" and spellName == "Gaseous Bloat" then
        if flags.dps and p.volatile and now - p.volatile < 25 then self:PPDpsCall() end
    elseif ev == "SPELL_AURA_REMOVED" and spellName == "Volatile Ooze Adhesive" then
        if p.adh and p.adh.name == dstName then p.adh = nil end
        if self.esc and self.esc.id == "soak" and self.esc.who == dstName then self.esc.untilT = now end
        if dstName == me() then p.ozSent = nil end
    elseif ev == "SPELL_CAST_SUCCESS" and srcName and (self.DROP_CASTS[spellId] or self.DROP_CASTS[spellName or ""]) then
        p.dropped = p.dropped or {}
        p.dropped[srcName] = now
    elseif (ev == "SPELL_DAMAGE" or ev == "SPELL_MISSED") and spellName == "Ooze Eruption" then
        if dstName == me() then p.hitMe = now
        elseif not p.eruptAt or now - p.eruptAt > 3 then p.eruptAt, p.eruptWho = now, p.adh and p.adh.name end
    end
end
-- 4 times a second in the fight: the late DPS call, the yell, my "ooze within 20 yards"
function BA:PPTick(now)
    local p = self.pp
    local flags = self:PPFlags()
    -- no target seen 8 seconds after Volatile Experiment: call it anyway
    if flags.dps and p.volatile and not p.dpsShown and now - p.volatile >= 8 and now - p.volatile < 25 then self:PPDpsCall() end
    -- heroic: an eruption I was not in, with Ooze Variable, as DPS: yell it
    if p.eruptAt and now - p.eruptAt >= 0.6 then
        local soaked = p.hitMe and p.hitMe >= p.eruptAt - 0.5
        if flags.yell and not soaked and UnitDebuff("player", "Ooze Variable") and not UnitIsDeadOrGhost("player")
           and p.eruptWho ~= me() and not UnitDebuff("player", "Gaseous Bloat") then
            SendChatMessage(self.SOAK_YELL, "YELL")
        end
        p.eruptAt, p.eruptWho = nil, nil
    end
    -- the ooze is on me: tell the paladins when it is within 20 yards
    if UnitDebuff("player", "Volatile Ooze Adhesive") and not p.ozSent and self:OozeNear(self.OOZE_NPC, 20) then
        p.ozSent = true
        if SendAddonMessage and GetNumRaidMembers() > 0 then SendAddonMessage(self.PREFIX, "assign:oz:n=" .. me() .. ";s=1", "RAID") end
    end
end
function BA:OnOz(sender, body)
    local s = body and tonumber(body:match("s=(%d)"))
    if not sender then return end
    self.ozHeard[sender] = { at = GetTime(), near = s == 1 }
end
-- Paladins on Putricide: the green ooze's target, when to HoP them: the ooze within 20 yards
-- of them (their Bastion says so; without Bastion: 6 seconds after it picked them) and they
-- did not drop it themselves (bubble, Ice Block, Blink, Feign Death, Fade, Vanish, Shadowmeld,
-- a HoP). Only the first paladin in the plan's HoP order whose HoP is ready.
BA.HOP_FALLBACK = 6
function BA:PPHopTarget(now)
    local p = self.pp
    local adh = p.adh
    -- also from the debuffs, in case the log line was missed
    if not adh then
        for i = 1, GetNumRaidMembers() do
            local u = "raid" .. i
            if UnitDebuff(u, "Volatile Ooze Adhesive") then
                adh = { name = UnitName(u), at = now }; p.adh = adh
                break
            end
        end
    end
    if not adh or not adh.name then return nil end
    local u = self.UnitOf(adh.name)
    if not u or UnitIsDeadOrGhost(u) or not UnitDebuff(u, "Volatile Ooze Adhesive") then return nil end
    for _, b in ipairs(self.DROP_BUFFS) do if UnitBuff(u, b) then return nil end end
    if self.Unbubbleable(u) then return nil end                    -- Forbearance / Wings marker: HoP cannot land
    if p.dropped and p.dropped[adh.name] and p.dropped[adh.name] >= adh.at - 0.5 then return nil end
    local heard = self.ozHeard[adh.name]
    if heard and heard.at >= adh.at - 1 then
        if not heard.near then return nil end
    elseif now - adh.at < self.HOP_FALLBACK then
        return nil
    end
    -- the order: the plan's HoP rule on Putricide (first ready paladin takes it)
    local order
    for _, m in ipairs(self:MyRules(self.PP)) do if m.rule.spell == 10278 then order = m.rule.people end end
    if order and #order > 0 then
        local used = self.used[10278]
        for _, who in ipairs(order) do
            local ready
            if who == me() then ready = self:MyReady(10278)
            else
                local wu = self.UnitOf(who)
                ready = wu and not UnitIsDeadOrGhost(wu) and UnitIsConnected(wu) and (not used[who] or now - used[who] > 300)
            end
            if ready then
                if who ~= me() then return nil end
                break
            end
        end
    end
    return adh.name
end
local ppEv = CreateFrame("Frame")
ppEv:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
ppEv:SetScript("OnEvent", function(_, _, _, ev, _, srcName, _, _, dstName, _, spellId, spellName)
    if spellName == "Unstable Experiment" or spellName == "Volatile Experiment" or spellName == "Ooze Variable" or spellName == "Gas Variable"
       or spellName == "Volatile Ooze Adhesive" or spellName == "Gaseous Bloat" or spellName == "Ooze Eruption"
       or (ev == "SPELL_CAST_SUCCESS" and (BA.DROP_CASTS[spellId] or BA.DROP_CASTS[spellName or ""])) then
        BA:OnPPLog(ev, srcName, dstName, spellId, spellName, GetTime())
    end
end)
BA.ppFrame = ppEv

-- ---------- Blood Prince Council (1 Dec) ----------
-- Rules on the Blood Princes carry:
--   warn "prison:100" (the Holy's DSac): flash when the raid's Shadow Prison stacks add up to
--     100 or more, your spell is ready, and no Empowered Shock Vortex is near (DBM bar within
--     8 s or a cast in the last 7 s)
--   warn "vyell": after each Empowered Shock Vortex, yell who was within 12 yards of you. The log
--     names the player whose vortex did the damage [LOG 27 Nov: SPELL_DAMAGE source = the player],
--     so "their vortex hit me" or "my vortex hit them" means they were close.
--   warn "keep:<npc>/<debuff>/<icon>": a line while that boss has more than 1 HP and lacks the debuff
--     (Keleseth and Curse of Tongues: the inactive princes sit at 1 HP)
--   warn "on:<EVENT>/<spell name>/<icon>/<secs>": a short flash when that log line happens
--     (priests: Mass Dispel on Glittering Sparks; Lady: on a Frostbolt Volley)
BA.BPC = 37970
BA.dbmBars = {}
BA.bpc = {}
BA.CLASS_ICON = { ROGUE = "{star}", DRUID = "{circle}", PALADIN = "{diamond}", HUNTER = "{triangle}", PRIEST = "{moon}",
                  MAGE = "{square}", SHAMAN = "{square}", DEATHKNIGHT = "{cross}", WARLOCK = "{diamond}", WARRIOR = "{skull}" }
BA.CLASS_WORD = { DEATHKNIGHT = "DEATH KNIGHT" }
function BA:RuleWarns(cid, pattern)
    local out = {}
    for _, m in ipairs(self:MyRules(cid)) do
        local w = m.rule.warn
        local x
        if w then x = w:match(pattern) end
        if x then out[#out + 1] = { rule = m.rule, arg = x } end
    end
    return out
end
function BA:VortexNear(now)
    for _, b in pairs(self.dbmBars) do
        if b.spell == 72039 and b.ends - now <= 8 and b.ends - now >= -1 then return true end
    end
    return self.bpc.castAt and now - self.bpc.castAt < 7 or false
end
function BA:PrisonStacks()
    local total = 0
    local function add(u)
        local name, _, _, count = UnitDebuff(u, "Shadow Prison")
        if name then total = total + math.max(1, tonumber(count) or 1) end
    end
    local n = GetNumRaidMembers()
    if n > 0 then for i = 1, n do add("raid" .. i) end else add("player") end
    return total
end
function BA:PrisonWarning(now)
    if not UnitAffectingCombat("player") or self:CurrentBoss() ~= self.BPC then return end
    for _, x in ipairs(self:RuleWarns(self.BPC, "^prison:(%d+)")) do
        local need, sp = tonumber(x.arg), tonumber(x.rule.spell) or 0
        if sp > 0 and self:MyReady(sp) and not self:VortexNear(now) and (not self.bpc.prisonAt or now - self.bpc.prisonAt > 15) then
            local total = self:PrisonStacks()
            if total >= need then
                self.bpc.prisonAt = now
                PlaySound("RaidWarning")
                self:Pulse({ kind = "pulse", arg = tostring(sp), to = now + 4,
                             text = ((self.SpellName(sp) or "?") .. " now: Shadow Prison " .. total .. " stacks"):upper() })
            end
        end
    end
end
function BA:KeepDebuffWarning()
    if not UnitAffectingCombat("player") then return end
    local cid = self:CurrentBoss()
    if not cid then return end
    for _, x in ipairs(self:RuleWarns(cid, "^keep:([^:]+)")) do
        local npc, debuff, icon = x.arg:match("^(%d+)/([^/]+)/?(%d*)$")
        npc = tonumber(npc)
        local u = npc and self:OozeUnit(npc)
        if u and not UnitIsDead(u) and (UnitHealth(u) or 0) > 1 and not UnitDebuff(u, debuff) then
            local _, _, tex = GetSpellInfo(tonumber(icon) or 0)
            return (debuff .. " on " .. (UnitName(u) or "the boss")):upper(), tex
        end
    end
end
-- the yell after an Empowered Shock Vortex
function BA:VortexYell()
    local b = self.bpc
    local list = {}
    for name in pairs(b.close or {}) do list[#list + 1] = name end
    b.close, b.closeAt = nil, nil
    if #list == 0 then return end
    table.sort(list)
    local parts = {}
    for i, name in ipairs(list) do
        if i > 5 then break end
        local u = self.UnitOf(name)
        local _, cls = UnitClass(u or "")
        cls = cls or "?"
        parts[#parts + 1] = (self.CLASS_ICON[cls] and (self.CLASS_ICON[cls] .. " ") or "") .. (self.CLASS_WORD[cls] or cls) .. " - " .. name
    end
    local msg = "I WAS CLOSE TO: " .. table.concat(parts, ", ")
    if #msg > 250 then msg = msg:sub(1, 250) end
    SendChatMessage(msg, "YELL")
end
function BA:OnBPCLog(ev, srcName, dstName, spellName, now)
    local b = self.bpc
    if spellName == "Empowered Shock Vortex" then
        if ev == "SPELL_CAST_START" then b.castAt = now return end
        if ev ~= "SPELL_DAMAGE" and ev ~= "SPELL_MISSED" then return end
        if not srcName or srcName == dstName or not self.UnitOf(srcName) then return end    -- the prince's own hits: not a player's vortex
        local other
        if dstName == me() then other = srcName elseif srcName == me() then other = dstName end
        if other and self.UnitOf(other) then
            if #self:RuleWarns(self.BPC, "^(vyell)") == 0 then return end
            b.close = b.close or {}
            b.close[other] = true
            b.closeAt = b.closeAt or now
        end
    end
end
-- "on:" flashes: the watched names, rebuilt once a second
BA.onWatch = {}
-- "after:<spell name>/<seconds>/<icon>": once per fight, that many seconds after the spell is first
-- seen in the log (Sindragosa phase 2: Aura Mastery 15 s apart from the first Mystic Buffet)
BA.firstSeen, BA.afterFired, BA.afterList = {}, {}, {}
function BA:AfterTick(now)
    for _, a in ipairs(self.afterList) do
        local seen = self.firstSeen[a.name]
        if seen and now >= seen + a.delay and not self.afterFired[a.rule] then
            self.afterFired[a.rule] = true
            if now - (seen + a.delay) < 5 then
                PlaySound("RaidWarning")
                local sp = a.rule.spell and tonumber(a.rule.spell) or 0
                local word = (sp > 0 and self.SpellName(sp) or "GO"):upper() .. " NOW"
                self:Pulse({ kind = "pulse", arg = tostring(a.icon), to = now + 3, text = word .. ": " .. (a.rule.text or ""):upper() })
            end
        end
    end
end
function BA:RebuildOnWatch()
    local w = {}
    local cid = self:CurrentBoss()
    self.afterList = {}
    if cid then
        for _, x in ipairs(self:RuleWarns(cid, "^after:([^:]+)")) do
            local name, delay, icon = x.arg:match("^([^/]+)/([%d%.]+)/?(%d*)$")
            if name then
                self.afterList[#self.afterList + 1] = { name = name, delay = tonumber(delay), icon = tonumber(icon) or 0, rule = x.rule }
                w[name] = w[name] or {}
            end
        end
        for _, x in ipairs(self:RuleWarns(cid, "^on:([^:]+)")) do
            local evt, name, icon, secs = x.arg:match("^(%u[%u_]*)/([^/]+)/(%d+)/?([%d%.]*)$")
            if evt then
                w[name] = w[name] or {}
                table.insert(w[name], { ev = evt, icon = tonumber(icon), secs = tonumber(secs) or 2, rule = x.rule })
            end
        end
    end
    self.onWatch = w
end
BA.onShown = {}
function BA:OnWatchedLog(ev, spellName, now)
    local list = self.onWatch[spellName]
    if not list then return end
    self.firstSeen[spellName] = self.firstSeen[spellName] or now
    for _, o in ipairs(list) do
        if o.ev == ev and (not self.onShown[o.rule] or now - self.onShown[o.rule] > 3) then
            self.onShown[o.rule] = now
            PlaySound("RaidWarning")
            self:Pulse({ kind = "pulse", arg = tostring(o.icon), to = now + o.secs, text = (o.rule.text or spellName):upper() })
        end
    end
end
local bpcEv = CreateFrame("Frame")
bpcEv:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
bpcEv:SetScript("OnEvent", function(_, _, _, ev, _, srcName, _, _, dstName, _, _, spellName)
    if not spellName then return end
    if spellName == "Empowered Shock Vortex" then BA:OnBPCLog(ev, srcName, dstName, spellName, GetTime()) end
    if BA.onWatch[spellName] then BA:OnWatchedLog(ev, spellName, GetTime()) end
end)
BA.bpcFrame = bpcEv

-- ---------- Blood-Queen Lana'thel (1 Dec) ----------
BA.LANA = 37955
BA.lana = { n = 0 }
-- which Swarming Shadows this is (1st, 2nd, 3rd ...); back to 1 after each air phase
function BA:OnSwarmCast(target, now)
    local l = self.lana
    if not l.last or now - l.last > 5 then l.n = (l.n or 0) + 1 end
    l.last, l.target, l.targetAt = now, target, now
    if target == me() then self:Escape(71264, "cast") end
end
-- "sspots:x1a,y1a,x1b,y1b/x2a,.../x3a,.../level": the leader's path per Swarming Shadows (1st/2nd/3rd),
-- point a = towards the wall, point b = round along the wall; "-" = not saved
function BA:SwarmPath()
    local cid = self.LANA
    for _, x in ipairs(self:RuleWarns(cid, "^sspots:([^:]+)")) do
        local sets = {}
        for part in (x.arg .. "/"):gmatch("([^/]*)/") do sets[#sets + 1] = part end
        local level = tonumber(sets[#sets])
        local k = ((math.max(1, self.lana.n or 1) - 1) % 3) + 1
        local xa, ya, xb, yb = (sets[k] or ""):match("^([%d%.]+),([%d%.]+),([%d%.]+),([%d%.]+)$")
        if xa then return { { tonumber(xa), tonumber(ya) }, { tonumber(xb), tonumber(yb) } }, level, k end
        local x1, y1 = (sets[k] or ""):match("^([%d%.]+),([%d%.]+)$")
        if x1 then return { { tonumber(x1), tonumber(y1) } }, level, k end
    end
end
-- the escape's words: skip it, or run (with mobility / Nitro) to your spot; druids + Barkskin
function BA:SwarmEscape(e, skipping)
    local _, cls = UnitClass("player")
    if skipping then
        e.text = "SWARMING SHADOWS ON YOU: " .. (e.how or "SKIP IT")
        return
    end
    local extra = ""
    if cls == "DRUID" and self.SpellReady and self.SpellReady(22812) then extra = " + BARKSKIN" end
    local path, level, k = self:SwarmPath()
    local here = GetCurrentMapDungeonLevel and GetCurrentMapDungeonLevel()
    if e.how then e.how = e.how .. " NOW" end
    if path and not (level and here and level ~= 0 and level ~= here) then
        e.path, e.pathI, e.arrowXY = path, 1, path[1]
        e.howBase = e.how
        e.text = ("SWARMING SHADOWS: RUN THE FIRE TO SPOT %d%s"):format(k, extra)
    else
        e.text = "SWARMING SHADOWS: RUN THE FIRE CLOSE TO THE WALL" .. extra
    end
end

-- yards to a raid member: DBM's own range check first, then the map
function BA:UnitYards(u)
    if DBM and DBM.RangeCheck and DBM.RangeCheck.GetDistance then
        local ok, d = pcall(DBM.RangeCheck.GetDistance, DBM.RangeCheck, u)
        if ok and tonumber(d) then return tonumber(d) end
    end
    local px, py = self:MyMapPos()
    local x, y = GetPlayerMapPosition(u)
    local w, h = self:MapYards()
    if not (px and x and w) or (x == 0 and y == 0) then return nil end
    return math.sqrt(((x - px) * w) ^ 2 + ((y - py) * h) ^ 2)
end
-- "stackon:<Name>": stay within 3.5 yards of them on Lana'thel (not in the air phase, not with
-- Swarming Shadows). Returns name, unit, yards or nil.
BA.STACK_YARDS = 3.5
function BA:StackOn(now)
    if not UnitAffectingCombat("player") or self:CurrentBoss() ~= self.LANA then return nil end
    if self.lana.airUntil and now < self.lana.airUntil then return nil end
    if UnitDebuff("player", "Swarming Shadows") then return nil end
    for _, x in ipairs(self:RuleWarns(self.LANA, "^stackon:([^:]+)")) do
        local name = x.arg
        if name == me() then return nil end
        local u = self.UnitOf(name)
        if not u or UnitIsDeadOrGhost(u) then return nil end
        return name, u, self:UnitYards(u)
    end
end
local lanaEv = CreateFrame("Frame")
lanaEv:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
lanaEv:RegisterEvent("PLAYER_REGEN_ENABLED")
lanaEv:SetScript("OnEvent", function(_, event, _, ev, _, _, _, _, _, _, _, spellName)
    local l = BA.lana
    if event == "PLAYER_REGEN_ENABLED" then BA.lana = { n = 0 } return end
    local now = GetTime()
    if spellName == "Incite Terror" and ev == "SPELL_AURA_APPLIED" then l.airUntil = math.max(l.airUntil or 0, now + 14)
    elseif spellName == "Bloodbolt Whirl" and ev == "SPELL_AURA_APPLIED" then l.airUntil = now + 10
    elseif spellName == "Bloodbolt Whirl" and ev == "SPELL_AURA_REMOVED" then l.airUntil = now; l.n = 0 end
end)
BA.lanaFrame = lanaEv
-- "airspread:8": in Lana'thel's air phase, nobody within that many yards (not the tanks: they are not in the rule)
function BA:AirSpreadWarning(now)
    if not UnitAffectingCombat("player") or self:CurrentBoss() ~= self.LANA then return nil end
    local l = self.lana
    if not (l.airUntil and now < l.airUntil) then return nil end
    for _, x in ipairs(self:RuleWarns(self.LANA, "^airspread:([%d%.]+)")) do
        local yards = tonumber(x.arg) or 8
        local close = {}
        for i = 1, GetNumRaidMembers() do
            local u = "raid" .. i
            if not UnitIsUnit(u, "player") and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and self:FriendNear(u, yards) then
                close[#close + 1] = (UnitName(u) or "?"):upper()
            end
        end
        if #close > 0 then
            local who = table.concat(close, ", ", 1, math.min(3, #close)) .. (#close > 3 and (" +" .. (#close - 3)) or "")
            local _, _, tex = GetSpellInfo(71772)
            return ("AIR PHASE, SPREAD: %s WITHIN %d YARDS"):format(who, yards), tex
        end
    end
end
-- the first paladin in the plan's order (rule with this spell) whose spell is ready: is it me?
function BA:FirstReadyIsMe(cid, spell, cd, now)
    local order
    for _, m in ipairs(self:MyRules(cid)) do if m.rule.spell == spell then order = m.rule.people end end
    if not order or #order == 0 then return true end
    local used = self.used[spell] or {}
    for _, who in ipairs(order) do
        local isReady
        if who == me() then isReady = self:MyReady(spell)
        else
            local wu = self.UnitOf(who)
            isReady = wu and not UnitIsDeadOrGhost(wu) and UnitIsConnected(wu) and (not used[who] or now - used[who] > cd)
        end
        if isReady then return who == me() end
    end
    return false
end
-- Rets on Lana'thel: the Swarming Shadows target's square beats when it is my turn for Sacrifice
function BA:LanaSacTarget(now)
    local name
    for i = 1, GetNumRaidMembers() do
        local u = "raid" .. i
        if UnitDebuff(u, "Swarming Shadows") then name = UnitName(u) break end
    end
    if not name and self.lana.target and self.lana.targetAt and now - self.lana.targetAt < 7 then name = self.lana.target end
    if not name or name == me() then return nil end
    if not self:FirstReadyIsMe(self.LANA, 6940, 120, now) then return nil end
    return name
end
function BA:IsRet()
    if not GetTalentTabInfo then return false end
    local best, bestN = nil, -1
    for i = 1, 3 do
        local n = select(3, GetTalentTabInfo(i)) or 0
        if n > bestN then best, bestN = i, n end
    end
    return best == 3
end

-- ---------- my weapons off while I am mind controlled (1 Dec) ----------
-- A mind-controlled raider hits the raid with their own weapons (and the spell power on
-- them). On Dominate Mind on me: main hand, off hand and a ranged weapon (not a relic)
-- go into free bag slots; when it ends they go back on (weapons can be swapped in
-- combat). The links are kept in BastionDB.weaponsOff so a /reload mid-control still
-- puts them back. No free bag slot: that weapon stays on, and you are told.
BA.WEAPON_SLOTS = { 16, 17, 18 }
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }
local function itemIdOf(link) return link and tonumber(link:match("item:(%d+)")) end
function BA:FreeBagSlot(taken)
    for bag = 0, 4 do
        local free, btype = GetContainerNumFreeSlots(bag)
        if free and free > 0 and (btype == nil or btype == 0) then
            for slot = 1, GetContainerNumSlots(bag) do
                if not GetContainerItemLink(bag, slot) and not taken[bag .. ":" .. slot] then return bag, slot end
            end
        end
    end
end
function BA:WeaponsOff()
    local db = self:DB()
    if not db.weaponsMC then return end
    if CursorHasItem and CursorHasItem() then ClearCursor() end
    local taken, moved = {}, 0
    for _, s in ipairs(self.WEAPON_SLOTS) do
        local link = GetInventoryItemLink("player", s)
        local ok = link and not db.weaponsOff[s]
        if ok and s == 18 then
            local _, _, _, _, _, _, _, _, loc = GetItemInfo(link)
            ok = RANGED[loc or ""] or false
        end
        if ok then
            local bag, slot = self:FreeBagSlot(taken)
            if not bag then
                self:Print("|cffff5050no free bag slot:|r %s stays on while you are mind controlled.", link)
            else
                PickupInventoryItem(s)
                PickupContainerItem(bag, slot)
                taken[bag .. ":" .. slot] = true
                db.weaponsOff[s] = link
                moved = moved + 1
            end
        end
    end
    if moved > 0 then self.weaponsAt = GetTime() end
end
function BA:WeaponsBack()
    local db = self:DB()
    if not next(db.weaponsOff) then return end
    if UnitDebuff("player", self.MC) or UnitIsDeadOrGhost("player") then return end
    if CursorHasItem and CursorHasItem() then return end
    for _, s in ipairs(self.WEAPON_SLOTS) do
        local link = db.weaponsOff[s]
        if link then
            if itemIdOf(GetInventoryItemLink("player", s)) == itemIdOf(link) then
                db.weaponsOff[s] = nil
            else
                EquipItemByName(link, s)
            end
        end
    end
    if not next(db.weaponsOff) then
        self.weaponsTries = nil
        return true
    end
    -- still not on after 10 tries (1 a second): say so once, keep trying
    self.weaponsTries = (self.weaponsTries or 0) + 1
    if self.weaponsTries == 10 then
        local list = {}
        for _, l in pairs(db.weaponsOff) do list[#list + 1] = l end
        self:Print("|cffff5050could not put back:|r %s. Equip it yourself.", table.concat(list, " "))
    end
end
local wpn = CreateFrame("Frame")
wpn:RegisterEvent("UNIT_AURA")
wpn:RegisterEvent("PLAYER_REGEN_ENABLED")
wpn:RegisterEvent("PLAYER_ENTERING_WORLD")
wpn:RegisterEvent("PLAYER_UNGHOST")
wpn:RegisterEvent("PLAYER_ALIVE")
wpn:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then return end
    if UnitDebuff("player", BA.MC) then
        if not BA.mcOnMe then BA.mcOnMe = true; BA:WeaponsOff() end
    else
        BA.mcOnMe = nil
        BA:WeaponsBack()
    end
end)
wpn:SetScript("OnUpdate", function(f, el)
    f.acc = (f.acc or 0) + el
    if f.acc < 1 then return end
    f.acc = 0
    if not BA.mcOnMe and BastionDB and BastionDB.weaponsOff and next(BastionDB.weaponsOff) then BA:WeaponsBack() end
end)
BA.weaponFrame = wpn

-- ---------- the ranged in the melee yells it (1 Dec) ----------
BA.MELEE_CLASSES = { PALADIN = true, WARRIOR = true, DEATHKNIGHT = true, ROGUE = true }
BA.MELEE_YELL = "I AM AN IDIOT RANGED STANDING ON MELEE"
BA.MELEE_MIN, BA.MELEE_HOLD, BA.MELEE_EVERY = 3, 2, 20
function BA:MeleeYell(w, melee, now)
    if melee < self.MELEE_MIN then w.meleeSince = nil return end
    w.meleeSince = w.meleeSince or now
    if now - w.meleeSince < self.MELEE_HOLD then return end
    if self.yelledAt and now - self.yelledAt < self.MELEE_EVERY then return end
    self.yelledAt = now
    SendChatMessage(self.MELEE_YELL, "YELL")
end

-- ---------- "hit:Slime Spray": your spell beats when that spell hits you (1 Dec) ----------
-- Rotface druids: Barkskin when the Slime Spray is hitting you and Barkskin is ready.
-- Slime Spray damage 73190 [LOG 27 Nov] (by name, so every difficulty's id works).
BA.hitShown = {}
function BA:OnHit(spellName, now)
    local cid = self:CurrentBoss()
    if not cid or not spellName then return end
    for _, m in ipairs(self:MyRules(cid)) do
        local w = m.rule.warn
        local want
        if w then want = w:match("^hit:([^:]+)") end
        local sp = tonumber(m.rule.spell) or 0
        if want == spellName and sp > 0 and self:MyReady(sp) and (not self.hitShown[sp] or now - self.hitShown[sp] > 8) then
            self.hitShown[sp] = now
            PlaySound("RaidWarning")
            self:Pulse({ kind = "pulse", arg = tostring(sp), to = now + 3,
                         text = ((self.SpellName(sp) or "?") .. " now: " .. spellName .. " is hitting you"):upper() })
        end
    end
end
local hitEv = CreateFrame("Frame")
hitEv:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
hitEv:SetScript("OnEvent", function(_, _, _, ev, _, _, _, _, dstName, _, _, spellName)
    if (ev == "SPELL_DAMAGE" or ev == "SPELL_PERIODIC_DAMAGE") and dstName == me() then BA:OnHit(spellName, GetTime()) end
end)
BA.hitFrame = hitEv

-- The warning to show now, if any: text, or nil.
function BA:CheckWarnings(now)
    self:BossManaWarning(now)
    self:PrisonWarning(now)
    local text = self:AuraWarning()
    local icon
    for k, w in pairs(self.warns) do
        if now > w.to + 1 then self.warns[k] = nil
        elseif now >= w.from and now <= w.to then
            if w.kind == "range" then
                local u = self:FindBoss(w.cid)
                if u and self:InRange(u, w.yards) == false then
                    text = ("GET CLOSER TO THE BOSS (WITHIN %d YARDS)"):format(w.yards)
                end
            elseif w.kind == "onclass" and not w.fired then
                -- "DPS HUNTER SPIKE": only if someone of that class has the debuff (CLASS/Debuff/iconSpell)
                local cls, debuff, icon = tostring(w.arg):match("^(%u+)/([^/]+)/?(%d*)$")
                if cls then
                    local units = {}
                    for i = 1, GetNumRaidMembers() do units[#units + 1] = "raid" .. i end
                    for i = 1, GetNumPartyMembers() do units[#units + 1] = "party" .. i end
                    for _, u in ipairs(units) do
                        local _, c = UnitClass(u)
                        if c == cls and UnitDebuff(u, debuff) then
                            w.fired = true
                            self:Pulse({ kind = "pulse", arg = icon ~= "" and icon or "69057", to = now + 3,
                                         text = w.text .. " (" .. (UnitName(u) or "?"):upper() .. ")" })
                            break
                        end
                    end
                end
            elseif w.kind == "crowd" then
                -- "crowd:15/72385": nobody within that many yards, shown with that spell's icon beating
                -- and the names (like DBM's /range); only while you are in the fight with the boss
                -- "crowd:<yards>/<icon spell>/<pause debuff>/<yell>"
                local f = {}
                for part in (tostring(w.arg) .. "/"):gmatch("([^/]*)/") do f[#f + 1] = part end
                local yards, iconId, pause, yell = tonumber(f[1]) or 11, f[2], f[3], f[4] == "yell"
                -- "crowd:10/69240/Gas Spore": quiet while anyone in the group has that debuff
                local paused = false
                if pause and pause ~= "" then
                    if UnitDebuff("player", pause) then paused = true end
                    for i = 1, GetNumRaidMembers() do if not paused and UnitDebuff("raid" .. i, pause) then paused = true end end
                    for i = 1, GetNumPartyMembers() do if not paused and UnitDebuff("party" .. i, pause) then paused = true end end
                end
                local melee = 0
                if not paused and UnitAffectingCombat("player") and self:FindBoss(w.cid) then
                    local close = {}
                    for i = 1, GetNumRaidMembers() do
                        local u = "raid" .. i
                        if not UnitIsUnit(u, "player") and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and self:FriendNear(u, yards) then
                            close[#close + 1] = (UnitName(u) or "?"):upper()
                            local _, c = UnitClass(u)
                            if self.MELEE_CLASSES[c or ""] then melee = melee + 1 end
                        end
                    end
                    -- 1 Dec: a ranged in the melee pack (3+ Paladins / Warriors / DKs / Rogues within the
                    -- Vile Gas range for 2 seconds) yells it; once every 20 seconds at most
                    if yell then self:MeleeYell(w, melee, now) end
                    local n = #close
                    if n > 0 then
                        local who = table.concat(close, ", ", 1, math.min(3, n)) .. (n > 3 and (" +" .. (n - 3)) or "")
                        text = ("SPREAD: %s WITHIN %s YARDS"):format(who, (yards % 1 == 0) and tostring(yards) or ("%.1f"):format(yards))
                        local _, _, tex = GetSpellInfo(tonumber(iconId) or 72385)
                        icon = tex or "Interface\\Icons\\Spell_Deathknight_BloodBoil"
                    end
                end
                if yell and melee == 0 then w.meleeSince = nil end
            elseif w.kind == "clear" and not w.fired then
                -- "swap back your seal": once nobody in the raid has the debuff (the spikes are dead);
                -- if nobody got it within 5 seconds, go ahead anyway
                local any = false
                for i = 1, GetNumRaidMembers() do if UnitDebuff("raid" .. i, w.arg) then any = true break end end
                if not any then for i = 1, GetNumPartyMembers() do if UnitDebuff("party" .. i, w.arg) then any = true break end end end
                if not any and UnitDebuff("player", w.arg) then any = true end
                if any then w.seen = true end
                if (w.seen and not any) or (not w.seen and now - w.from > 5) then
                    w.fired = true
                    self:Pulse({ kind = "pulse", arg = "31801", text = w.text, to = now + 3 })
                end
            elseif w.kind == "late" and not w.done then
                self:LateCheck(w, now)
            elseif w.kind == "spot" and not w.fired then
                -- "spot:x,y,level": an arrow to the leader's saved spot, with the yards left
                w.fired = true
                self:SpotArrow(w, now)
            elseif (w.kind == "pulse" or w.kind == "arrow" or w.kind == "soon") and not w.fired then
                -- once, at its moment: the beating icon (or the arrow) with the call's words
                w.fired = true
                self:Pulse(w)
            elseif w.kind == "spread" then
                local n = self:Crowd()
                if n > 0 then text = ("SPREAD OUT: %d %s WITHIN %d YARDS"):format(n, n == 1 and "PLAYER" or "PLAYERS", w.yards) end
            elseif w.kind == "test" then
                text = "TEST: STAY WITHIN 15 YARDS OF THE BOSS"
            end
        end
    end
    -- Lana'thel's air phase: spread
    if not text then
        local at, ai = self:AirSpreadWarning(now)
        if at then text, icon = at, ai end
    end
    -- Curse of Tongues on Keleseth and the like: only when nothing else is up
    if not text then
        local kt, ki = self:KeepDebuffWarning()
        if kt then text, icon = kt, ki end
    end
    -- 1 Dec: the Lich King's Ice Sphere on you (people near you) or on someone near you
    if not text then
        local st, si = self:SphereWarning(now)
        if st then text, icon = st, si end
    end
    -- 1 Dec: your target is already stunned by another paladin's HoJ
    if not text then
        local st, si = self:StunGuard(now)
        if st then text, icon = st, si end
    end
    -- decurse / Cyclone the mind-controlled: on top of the rest (a few seconds to act)
    local ht, hi = self:RaidHelp(now)
    if ht then text, icon = ht, hi end
    return text, icon
end

-- ---------- HoJ: two paladins on the same add (1 Dec) ----------
-- 3.3.5 has no "cast on the Skull" (no unit for a raid mark, so no macro or button can
-- aim at one). So the check is on YOUR target: when you have a HoJ call on this boss
-- (Saurfang's Blood Beasts, the Lich King's Horrors and Val'kyrs), your HoJ is ready
-- and the add you target is already stunned by someone else, it says so, with how long
-- is left and a free one with its raid mark if anyone in the raid targets one.
-- npc ids [LOG] from the GUIDs: Blood Beast 0x966C, Val'kyr Shadowguard 0x8F01, Shambling Horror 0x9342
BA.STUN_MOBS = { [38508] = "BLOOD BEAST", [36609] = "VAL'KYR", [37698] = "HORROR" }
-- the stuns that share HoJ's diminishing returns
BA.STUNS = { "Hammer of Justice", "Kidney Shot", "Bash", "Maim", "Deep Freeze", "Concussion Blow", "Shadowfury", "War Stomp" }
function BA.StunOn(u)
    for _, n in ipairs(BA.STUNS) do
        local name, _, _, _, _, _, expires, caster = UnitDebuff(u, n)
        if name then return n, expires, caster end
    end
end
function BA:HasRuleSpell(cid, spell)
    for _, m in ipairs(self:MyRules(cid)) do if m.rule.spell == spell then return true end end
    return false
end
function BA:StunGuard(now)
    if not UnitAffectingCombat("player") or not UnitExists("target") then return end
    local cid = self:CurrentBoss()
    if not cid or not self:HasRuleSpell(cid, 10308) then return end
    local tg = UnitGUID("target")
    local npc = self.NpcId(tg)
    local mob = npc and self.STUN_MOBS[npc]
    if not mob or UnitIsDead("target") then return end
    local stun, expires, caster = self.StunOn("target")
    if not stun or (caster and UnitIsUnit(caster, "player")) then return end
    if not self:MyReady(10308) then return end                       -- nothing to save
    local who = (caster and UnitName(caster)) or "SOMEONE"
    local left = math.max(0, (expires or 0) - GetTime())
    -- a free one of the same kind that someone in the raid targets (marked ones first)
    local free, seen = nil, { [tg] = true }
    local units = { "focus", "mouseover" }
    for i = 1, GetNumRaidMembers() do units[#units + 1] = "raid" .. i .. "target" end
    for _, u in ipairs(units) do
        local g = UnitExists(u) and UnitGUID(u)
        if g and not seen[g] and self.NpcId(g) == npc and not UnitIsDead(u) then
            seen[g] = true
            if not self.StunOn(u) then
                local mk = GetRaidTargetIndex and GetRaidTargetIndex(u)
                if mk then free = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_" .. mk .. ":0|t" break end
                free = free or "ONE WITHOUT A MARK"
            end
        end
    end
    local text = ("%s ALREADY STUNNED BY %s (%.0fS LEFT)"):format(mob, who:upper(), left)
    if free then text = text .. " - HOJ THE FREE ONE: " .. free
    else text = text .. " - HOLD YOUR HOJ" end
    local _, _, tex = GetSpellInfo(10308)
    return text, tex or "Interface\\Icons\\Spell_Holy_SealOfMight"
end

-- ---------- the Lich King's Ice Spheres (1 Dec) ----------
-- "a warning when the sphere is on you and people around you (8 yards): tell them to
-- move away". The game logs no target for a sphere, so (like DBM) we read it from the
-- sphere itself: any Ice Sphere someone in the raid targets (or you mouse over), and
-- whom IT targets. Sphere on you with raiders within 8 yards: "MOVE AWAY FROM <names>"
-- and one /say so raiders without Bastion see it too. Sphere on someone within 8
-- yards of you: "MOVE AWAY FROM <them>". Ice Sphere npc 36633 [LOG] (GUID 0x8F19).
BA.SPHERE_NPC, BA.SPHERE_YARDS = 36633, 8
BA.SPHERE_SAY = "Ice Sphere on me: move away from me!"
BA.sphereSeen = {}
function BA:SphereScan(now)
    local units = { "target", "focus", "mouseover" }
    for i = 1, GetNumRaidMembers() do units[#units + 1] = "raid" .. i .. "target" end
    for _, u in ipairs(units) do
        local g = UnitExists(u) and UnitGUID(u)
        if g and self.NpcId(g) == self.SPHERE_NPC and not UnitIsDead(u) then
            local t = UnitName(u .. "target")
            if t then self.sphereSeen[g] = { name = t, at = now } end
        end
    end
    -- a sphere nobody has looked at for 1.5 seconds is gone (or nobody can see it)
    for g, e in pairs(self.sphereSeen) do if now - e.at > 1.5 then self.sphereSeen[g] = nil end end
end
function BA:Within(u, yards)
    local d = self:UnitYards(u)
    if d then return d <= yards end
    return self:FriendNear(u, yards)
end
function BA:SphereWarning(now)
    if self:CurrentBoss() ~= 36597 or not UnitAffectingCombat("player") then return end
    self:SphereScan(now)
    local me = UnitName("player")
    local onMe, others = false, {}
    for g, e in pairs(self.sphereSeen) do
        if e.name == me then onMe = g else others[#others + 1] = e.name end
    end
    local _, _, icon = GetSpellInfo(69099)
    icon = icon or "Interface\\Icons\\Spell_Frost_FrozenCore"
    if onMe then
        local close = {}
        for i = 1, GetNumRaidMembers() do
            local u = "raid" .. i
            if not UnitIsUnit(u, "player") and UnitIsConnected(u) and not UnitIsDeadOrGhost(u) and self:Within(u, self.SPHERE_YARDS) then
                close[#close + 1] = (UnitName(u) or "?"):upper()
            end
        end
        if #close == 0 then return end                       -- nobody near: nothing to do
        if self.sphereSaid ~= onMe then                      -- one /say per sphere
            self.sphereSaid = onMe
            SendChatMessage(self.SPHERE_SAY, "SAY")
        end
        local n = #close
        return ("ICE SPHERE ON YOU: MOVE AWAY FROM %s"):format(table.concat(close, ", ", 1, math.min(3, n)) .. (n > 3 and (" +" .. (n - 3)) or "")), icon
    end
    for _, name in ipairs(others) do
        local u = self.UnitOf(name)
        if u and not UnitIsDeadOrGhost(u) and self:Within(u, self.SPHERE_YARDS) then
            return ("ICE SPHERE ON %s: MOVE AWAY FROM THEM"):format(name:upper()), icon
        end
    end
end

-- ---------- "you have not cast it yet" (1 Dec, the Lich King) ----------
-- "late:<spell>:<secs>": a second after the countdown hits 0, if you have not cast
-- that spell (from 4 seconds before the call), its icon beats in the middle of the
-- screen with "<SPELL> NOW!" until you cast it or <secs> pass. Not when the spell is
-- on its cooldown from earlier, you do not have it, or you are dead.
BA.myCasts = {}
function BA:CastSince(id, t)
    local name = self.SpellName(id)
    return name and (self.myCasts[name] or -1e9) >= t
end
function BA:CanStillCast(id)
    if UnitIsDeadOrGhost("player") then return false end
    local name = self.SpellName(id)
    if not name or not GetSpellCooldown then return false end
    local start, dur = GetSpellCooldown(name)
    if not start then return false end                       -- not in your spellbook
    return start == 0 or (start + (dur or 0) - GetTime()) <= 1.6
end
function BA:LateCheck(w, now)
    local id = tonumber(w.arg)
    if not id then w.done = true return end
    if self:CastSince(id, w.from - 4) or not self:CanStillCast(id) then
        w.done = true
        if self.esc and self.esc.id == "late" then self.esc = nil end
        return
    end
    if now < w.from + 1 or w.shown then return end
    if self.esc and self.esc.id ~= "late" and now < (self.esc.untilT or 0) then return end   -- an escape call wins
    w.shown = true
    local name = self.SpellName(id) or "?"
    local _, _, tex = GetSpellInfo(id)
    local x = { how = name:upper() .. " NOW!", text = "YOU HAVE NOT CAST IT YET", tex = tex, untilT = w.to, start = now, id = "late" }
    self.esc = x
    if self.UI and self.UI.ShowEscape then self.UI:ShowEscape(x) end
    PlaySound("RaidWarning")
end

-- ---------- /ba status: why is there no plan? ----------
function BA:Status()
    local raid, party = GetNumRaidMembers(), GetNumPartyMembers()
    self:Print("v%s. Group: %s. Taking plans from: %s.", self.VERSION,
        raid > 0 and ("raid of " .. raid) or (party > 0 and ("party of " .. (party + 1)) or "|cffff5050none (you must be in the leader's party or raid)|r"),
        self:DB().leaderOnly and "the raid leader only" or "raid leader and assistants (anyone in a party)")
    if self.newest then DEFAULT_CHAT_FRAME:AddMessage(("  |cffff9050Outdated: %s is out (heard from %s).|r"):format(self.newest, self.newestFrom or "?")) end
    local any = false
    for sender, h in pairs(self.heard) do
        any = true
        DEFAULT_CHAT_FRAME:AddMessage(("  from %s: %d taken, %d ignored%s, last %ds ago"):format(sender, h.ok, h.ignored,
            h.why and (" (" .. h.why .. ")") or "", math.floor(GetTime() - (h.at or GetTime()))))
    end
    if not any then
        DEFAULT_CHAT_FRAME:AddMessage("  |cffff9050No plan messages reached this client since login.|r Both characters must be in the same party or raid when the leader clicks Send to addon.")
    end
    local cid = self:CurrentBoss()
    local plan = cid and self:DB().plans[cid]
    if plan then
        DEFAULT_CHAT_FRAME:AddMessage(("  plan: %s from %s, %d rules, %d for you"):format(self:BossName(cid), plan.from or "?", #(plan.rules or {}), #self:MyRules(cid)))
    end
end

-- ---------- /bastion who: who in the raid has Bastion ----------
-- Raid leader or assistant only (others are not answered). Every Bastion in
-- the raid whispers back its version; 4 seconds later the list is printed.
function BA:Who()
    local raid, party = GetNumRaidMembers(), GetNumPartyMembers()
    if raid == 0 and party == 0 then self:Print("Join a party or raid first.") return end
    if raid > 0 then
        local isLead = IsRaidLeader() or IsRaidOfficer()
        if not isLead then self:Print("Only the raid leader or an assistant can ask (raiders do not answer anyone else).") return end
    end
    self.pongs = { [me()] = self.VERSION }
    self.whoAt = GetTime()
    SendAddonMessage(self.PREFIX, "assign:png:x=1", raid > 0 and "RAID" or "PARTY")
    self:Print("Asking who has Bastion...")
end
function BA:OnPong(sender, p)
    if self.pongs and sender then self.pongs[sender] = self.ParseVersion(p.v) and p.v or "?" end
    self:SeenVersion(p.v, sender)
end
function BA:WhoReport()
    local have, missing = {}, {}
    local roster = {}
    if GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do local n = GetRaidRosterInfo(i); if n then roster[#roster + 1] = n end end
    else
        roster[1] = me()
        for i = 1, GetNumPartyMembers() do local n = UnitName("party" .. i); if n then roster[#roster + 1] = n end end
    end
    table.sort(roster)
    local newest = self.VERSION
    for _, v in pairs(self.pongs) do if self.CompareVersion(v, newest) == 1 then newest = v end end
    for _, n in ipairs(roster) do
        local v = self.pongs[n]
        if v then
            have[#have + 1] = (v == newest) and ("|cff60ff60" .. n .. "|r") or ("|cffffd25a" .. n .. " (" .. v .. ")|r")
        else missing[#missing + 1] = "|cffff6060" .. n .. "|r" end
    end
    self:Print("%d of %d have Bastion: %s", #have, #roster, #have > 0 and table.concat(have, ", ") or "nobody")
    if #missing > 0 then DEFAULT_CHAT_FRAME:AddMessage("  without it: " .. table.concat(missing, ", ")) end
    DEFAULT_CHAT_FRAME:AddMessage("  |cff9a9aa0green = up to date, yellow = older version (number shown)|r")
    self.pongs, self.whoAt = nil, nil
end

-- ---------- "your Bastion is outdated" (1 Dec) ----------
-- Where a newer version number can come from:
--   * the raid leader's plan push: RLR puts the newest Bastion it knows in "bv",
--   * other Bastions: each says its version once to the guild at login and to the
--     raid when you join one ("assign:hi"); an older one hearing it learns it is old,
--     a newer one hearing an old "hi" answers once (after a random wait, and only
--     if nobody newer answered first, so 20 guildies do not all answer at once).
-- A number is only taken if it looks like one ("1.2.3"): it is printed in chat,
-- and a crafted "version" full of |H link codes must never reach the chat frame.
function BA.ParseVersion(v)
    v = tostring(v or "")
    if #v > 12 or not v:match("^%d+%.%d+%.?%d*$") then return nil end
    local a, b, c = v:match("^(%d+)%.(%d+)%.?(%d*)$")
    return { tonumber(a), tonumber(b), tonumber(c) or 0 }, v
end
-- 1 when a is newer, -1 when older, 0 the same; nil when either is not a version
function BA.CompareVersion(a, b)
    local x, y = BA.ParseVersion(a), BA.ParseVersion(b)
    if not x or not y then return nil end
    for i = 1, 3 do
        if x[i] ~= y[i] then return x[i] > y[i] and 1 or -1 end
    end
    return 0
end

BA.newest = nil          -- the newest version heard this session, when newer than ours
BA.newestFrom = nil
function BA:VersionLabel()
    if self.newest then return ("v%s  |cffff9050(%s is out)|r"):format(self.VERSION, self.newest) end
    return "v" .. self.VERSION
end
function BA:SeenVersion(v, from)
    local cmp = self.CompareVersion(v, self.VERSION)
    if cmp ~= 1 then return cmp end
    if self.newest and self.CompareVersion(v, self.newest) ~= 1 then return 1 end
    self.newest, self.newestFrom = v, from
    if self.hubSub then self.hubSub:SetText("raid companion  " .. self:VersionLabel()) end
    if self.windowTitle then self.windowTitle:SetText("Bastion " .. self:VersionLabel()) end
    self:Print("|cffff9050Your Bastion is outdated:|r %s is out, you have %s. Get the new zip from your raid leader, then restart the game (a /reload does not load new files).", v, self.VERSION)
    if InCombatLockdown and InCombatLockdown() then self.outdatedLater = true else self:OutdatedBanner() end
    return 1
end
function BA:OutdatedBanner()
    self.outdatedLater = nil
    if not self.newest or not (RaidNotice_AddMessage and RaidWarningFrame) then return end
    RaidNotice_AddMessage(RaidWarningFrame, ("BASTION IS OUTDATED: %s IS OUT, YOU HAVE %s"):format(self.newest, self.VERSION),
        ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.5, b = 0.3 })
end

-- say our version: once to the guild after login, once to the raid on joining one
BA.hiSent = {}
function BA:SayHi(channel)
    if not SendAddonMessage or self.hiSent[channel] then return end
    if channel == "GUILD" and not (IsInGuild and IsInGuild()) then return end
    if channel == "RAID" and GetNumRaidMembers() == 0 then return end
    self.hiSent[channel] = GetTime()
    SendAddonMessage(self.PREFIX, "assign:hi:v=" .. self.VERSION, channel)
end
BA.hiReply = {}          -- channel -> { due, v } : an answer waiting for its random delay
BA.hiReplied = {}        -- channel -> when we last answered (one answer a minute at most)
function BA:OnHi(sender, p, channel)
    if sender == me() then return end
    local cmp = self:SeenVersion(p.v, sender)
    if cmp == nil then return end
    if channel ~= "GUILD" and channel ~= "RAID" then return end
    local wait = self.hiReply[channel]
    if cmp >= 0 then
        -- someone as new as us (or newer) spoke on this channel: our answer is not needed
        if wait and self.CompareVersion(p.v, wait.v) ~= -1 then self.hiReply[channel] = nil end
        return
    end
    -- theirs is older than ours: answer once, after 1-6 s, unless someone else does first
    if wait or (self.hiReplied[channel] and GetTime() - self.hiReplied[channel] < 60) then return end
    self.hiReply[channel] = { due = GetTime() + 1 + math.random() * 5, v = self.VERSION }
end
function BA:HiTick(now)
    for channel, w in pairs(self.hiReply) do
        if now >= w.due then
            self.hiReply[channel] = nil
            self.hiReplied[channel] = now
            if SendAddonMessage then SendAddonMessage(self.PREFIX, "assign:hi:v=" .. self.VERSION, channel) end
        end
    end
end

-- ---------- the beating icon / the arrow ----------
-- pulse: the spell's icon beats in the middle of the screen with the text.
-- arrow: an arrow points at the nearest raider of the class (map positions,
-- the way DBM's arrow does it: 3.3.5 gives players' positions, never the boss's).
function BA:NearestOfClass(cls)
    if SetMapToCurrentZone and not (WorldMapFrame and WorldMapFrame:IsShown()) then SetMapToCurrentZone() end
    local px, py = GetPlayerMapPosition("player")
    if not px or (px == 0 and py == 0) then return nil end
    local best, bestD
    local units = {}
    for i = 1, GetNumRaidMembers() do units[#units + 1] = "raid" .. i end
    for i = 1, GetNumPartyMembers() do units[#units + 1] = "party" .. i end
    for _, u in ipairs(units) do
        local _, c = UnitClass(u)
        if c == cls and not UnitIsUnit(u, "player") and not UnitIsDeadOrGhost(u) then
            local x, y = GetPlayerMapPosition(u)
            if x and not (x == 0 and y == 0) then
                local d = ((x - px) * 1.5) ^ 2 + (y - py) ^ 2
                if not bestD or d < bestD then best, bestD = u, d end
            end
        end
    end
    return best
end

-- the angle to turn the arrow by: 0 = straight ahead, counter-clockwise positive
function BA:ArrowAngle(unit)
    local px, py = GetPlayerMapPosition("player")
    if px == 0 and py == 0 and SetMapToCurrentZone and not (WorldMapFrame and WorldMapFrame:IsShown()) then
        SetMapToCurrentZone(); px, py = GetPlayerMapPosition("player")
    end
    local x, y = GetPlayerMapPosition(unit)
    if not (px and x) or (x == 0 and y == 0) then return nil end
    local dx, dy = (x - px) * 1.5, (y - py)                  -- 3.3.5 maps are 3:2 (width:height)
    if dx * dx + dy * dy < 1e-10 then return nil end
    -- bearing from north, counter-clockwise like GetPlayerFacing (map y grows to the south)
    local bearing = (math.atan2 or math.atan)(-dx, -dy)
    return bearing - (GetPlayerFacing and GetPlayerFacing() or 0)
end

-- ---------- arrows to a spot on the map (1 Dec, Blood Princes spread spots) ----------
-- The map's size in yards from DBM's table (Icecrown Citadel per map level), for the distance.
function BA:MapYards()
    if not (DBM and DBM.MapSizes and GetMapInfo and GetCurrentMapDungeonLevel) then return nil end
    local name = GetMapInfo()
    local level = GetCurrentMapDungeonLevel()
    if DungeonUsesTerrainMap and DungeonUsesTerrainMap() then level = level - 1 end
    local sz = name and DBM.MapSizes[name] and DBM.MapSizes[name][level]
    if sz then return sz[1], sz[2] end
end
function BA:MyMapPos()
    local px, py = GetPlayerMapPosition("player")
    if (not px or (px == 0 and py == 0)) and SetMapToCurrentZone and not (WorldMapFrame and WorldMapFrame:IsShown()) then
        SetMapToCurrentZone(); px, py = GetPlayerMapPosition("player")
    end
    if not px or (px == 0 and py == 0) then return nil end
    return px, py
end
-- angle (like ArrowAngle) and yards (nil when the map size is unknown) to a map point
function BA:PointAngle(x, y)
    local px, py = self:MyMapPos()
    if not px then return nil end
    local w, h = self:MapYards()
    local dx, dy = x - px, y - py
    local yards
    if w then yards = math.sqrt((dx * w) ^ 2 + (dy * h) ^ 2) end
    local ax, ay = dx * (w or 1.5), dy * (h or 1)
    if ax * ax + ay * ay < 1e-10 then return 0, yards end
    local bearing = (math.atan2 or math.atan)(-ax, -ay)
    return bearing - (GetPlayerFacing and GetPlayerFacing() or 0), yards
end
BA.SPOT_NEAR = 4      -- yards: "in place"
function BA:SpotArrow(w, now)
    local x, y, level = tostring(w.arg):match("^([%d%.]+),([%d%.]+),?(%d*)$")
    x, y, level = tonumber(x), tonumber(y), tonumber(level)
    if not x then return end
    local here = GetCurrentMapDungeonLevel and GetCurrentMapDungeonLevel()
    if level and here and level ~= 0 and here ~= level then return end      -- another map level: no arrow
    local e = { text = w.text, untilT = w.to, start = now, id = "spot", arrowXY = { x, y }, spotText = w.text }
    PlaySound("RaidWarning")
    self.esc = e
    if self.UI and self.UI.ShowEscape then self.UI:ShowEscape(e) end
end

function BA:Pulse(w)
    local now = GetTime()
    local x = { text = w.text, untilT = w.to, start = now, id = "warn:" .. w.kind, small = w.kind == "soon" or nil }
    if w.kind == "pulse" or w.kind == "soon" then
        local _, _, icon = GetSpellInfo(tonumber(w.arg) or 0)
        x.tex = icon or "Interface\\Icons\\Spell_Frost_FrostNova"
    else
        x.arrowTo = self:NearestOfClass(w.arg)
        if x.arrowTo then x.how = (UnitName(x.arrowTo) or ""):upper() end
    end
    self.esc = x
    if self.UI and self.UI.ShowEscape then self.UI:ShowEscape(x) end
end

-- ---------- Saurfang: who to Hand of Protection ----------
-- The plan's HoP rule (Rets, in order) carries "hop:Name3,Name1,...": the ranged
-- casters and healers with their talent tree. In the fight, for a Ret whose HoP is
-- ready: the raiders in that list with a Mark of the Fallen Champion (first) or
-- Boiling Blood, without Forbearance or a HoP already on them, go to the ready
-- Rets in plan order (Ret 1 takes the 1st, Ret 2 the 2nd ...). Another Ret's HoP
-- counts as used for 5 minutes after it is seen in the combat log. Yours is your
-- real cooldown. The warning stays until you cast it or they no longer need it.
BA.TREE_NAMES = {
    PRIEST = { "Discipline", "Holy", "Shadow" }, DRUID = { "Balance", "Feral", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    SHAMAN = { "Elemental", "Enhancement", "Restoration" }, PALADIN = { "Holy", "Protection", "Retribution" },
}
-- Two kinds of squares, the same machinery (1 Dec: "give druids the same button like
-- paladins but for Innervate, the target heartbeating when it is at 50% mana"):
--   hop: Hand of Protection (Saurfang): a Mark first, then Boiling Blood; no Forbearance
--   inn: Innervate (every boss): healers at 50% mana or less, lowest first; no Innervate on them
BA.SQUARE_KINDS = {
    hop = { spell = 10278, name = "Hand of Protection", verb = "HOP", cd = 300, debuff = "Forbearance", buff = "Hand of Protection" },
    inn = { spell = 29166, name = "Innervate", verb = "INNERVATE", cd = 180, buff = "Innervate" },
}
BA.used = { [10278] = {}, [29166] = {}, [6940] = {} }
BA.hopUsed = BA.used[10278]
local HOP = 10278
-- my squares rule on this boss, and its kind
function BA:HopRule(cid)
    for _, m in ipairs(self:MyRules(cid)) do
        local w = m.rule.warn
        local kind = w and w:match("^(%a+):")
        if kind and self.SQUARE_KINDS[kind] then return m.rule, kind end
    end
end
local function unitOf(name)
    if name == me() then return "player" end
    for i = 1, GetNumRaidMembers() do if UnitName("raid" .. i) == name then return "raid" .. i end end
    for i = 1, GetNumPartyMembers() do if UnitName("party" .. i) == name then return "party" .. i end end
end
BA.UnitOf = unitOf
function BA:MyReady(spell)
    local name = GetSpellInfo(spell)
    if not name then return false end
    local start, dur = GetSpellCooldown(name)
    if start == nil then return false end
    return start == 0 or start + (dur or 0) - GetTime() <= 1.6
end
function BA:MyHopReady() return self:MyReady(HOP) end
local function manaPct(u)
    local cur = UnitPower and UnitPower(u, 0) or (UnitMana and UnitMana(u)) or 0
    local max = UnitPowerMax and UnitPowerMax(u, 0) or (UnitManaMax and UnitManaMax(u)) or 0
    if not max or max <= 0 then return 1 end
    return cur / max
end
BA.ManaPct = manaPct
-- returns: target name, its unit, the words ("USE HOP ON PRIESTONE SHADOW PRIEST")
function BA:HopTarget(rule, now, kind)
    kind = kind or (rule.warn:match("^(%a+):")) or "hop"
    local K = self.SQUARE_KINDS[kind]
    local list = rule.warn:match("^%a+:([^:]*)") or ""
    -- who needs it, in order of need
    local need, later = {}, {}
    for entry in list:gmatch("[^,]+") do
        local name, tree = entry:match("^(.-)(%d)$")
        name = name or entry
        local u = unitOf(name)
        if u and UnitExists(u) and not UnitIsDeadOrGhost(u) and not (K.debuff and UnitDebuff(u, K.debuff)) and not (K.buff and UnitBuff(u, K.buff))
           and not (kind == "hop" and self.Unbubbleable(u)) then
            local e = { name = name, unit = u, tree = tonumber(tree) or 0 }
            if kind == "hop" then
                if UnitDebuff(u, "Mark of the Fallen Champion") then need[#need + 1] = e
                elseif UnitDebuff(u, "Boiling Blood") then later[#later + 1] = e end
            else
                -- "inn:Name1:70": the beat starts at that mana % (50 when not given)
                local at = tonumber(rule.warn:match(":(%d+)$") or "")
                if not at or at <= 0 then at = 50 end
                e.pct = manaPct(u)
                if e.pct <= at / 100 then need[#need + 1] = e end
            end
        end
    end
    if kind == "inn" then table.sort(need, function(a, b) return a.pct < b.pct end) end
    for _, e in ipairs(later) do need[#need + 1] = e end
    if #need == 0 then return nil end
    -- the casters whose spell is ready, in the plan's order; I take the target at my place
    local k = 0
    local used = self.used[K.spell]
    for _, who in ipairs(rule.people or {}) do
        local ready
        if who == me() then ready = self:MyReady(K.spell)
        else
            local u = unitOf(who)
            ready = u and not UnitIsDeadOrGhost(u) and UnitIsConnected(u) and (not used[who] or now - used[who] > K.cd)
        end
        if ready then
            k = k + 1
            if who == me() then
                local t = need[k]
                if not t then return nil end
                local _, cls = UnitClass(t.unit)
                local spec = cls and self.TREE_NAMES[cls] and self.TREE_NAMES[cls][t.tree] or ""
                local cname = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls or ""]) or (cls or "")
                local words = ("USE %s ON %s %s%s"):format(K.verb, t.name:upper(), spec ~= "" and (spec:upper() .. " ") or "", cname:upper())
                if kind == "inn" then words = words .. (" (%d%% MANA)"):format(math.floor(t.pct * 100 + 0.5)) end
                return t.name, t.unit, words
            end
        end
    end
end
-- the squares' people: the rule's list, { {name, tree}, ... }
function BA:HopList(rule)
    local out = {}
    for entry in ((rule and rule.warn or ""):match("^%a+:([^:]*)") or ""):gmatch("[^,]+") do
        local name, tree = entry:match("^(.-)(%d)$")
        out[#out + 1] = { name = name or entry, tree = tonumber(tree) or 0 }
    end
    return out
end
function BA:HopTick(now)
    local cid = self:CurrentBoss()
    local rule, kind = nil, nil
    if cid then rule, kind = self:HopRule(cid) end
    local name, unit, words
    local squares = nil
    if self.hopTestBar and now < self.hopTestBar.untilT then
        -- /ba hopbar: the squares with your group, the beat moving every 3 seconds; clicks only print
        local t = self.hopTestBar
        squares, kind = t.list, t.kind or "hop"
        local k = math.floor((now - t.start) / 3) % #t.list + 1
        name = t.list[k].name
        unit = BA.UnitOf(name) or "player"
        words = "TEST: USE " .. self.SQUARE_KINDS[kind].verb .. " ON " .. name:upper()
    elseif self.hopTestBar then
        self.hopTestBar = nil
        if self.UI and self.UI.hopbar then self.UI.hopbar.key = nil end
        self:Print("Squares test finished.")
    elseif self.hopTest and now < self.hopTest.untilT then
        name, unit, words, kind = self.hopTest.name, self.hopTest.unit, self.hopTest.words, "hop"
    elseif rule then
        squares = self:HopList(rule)
        if UnitAffectingCombat("player") and self:FindBoss(cid) then name, unit, words = self:HopTarget(rule, now, kind) end
    end
    if self.UI and self.UI.ShowHop then self.UI:ShowHop(name, unit, words, kind) end
    if self.UI and self.UI.UpdateHopBar then self.UI:UpdateHopBar(squares, name, kind) end
end
-- other paladins' HoP / druids' Innervate casts, for the order
local hopEv = CreateFrame("Frame")
hopEv:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
hopEv:SetScript("OnEvent", function(_, _, _, ev, _, srcName, _, _, _, _, spellId, spellName)
    if ev ~= "SPELL_CAST_SUCCESS" or not srcName then return end
    if spellId == HOP or spellName == "Hand of Protection" then BA.used[10278][srcName] = GetTime()
    elseif spellId == 29166 or spellName == "Innervate" then BA.used[29166][srcName] = GetTime()
    elseif spellId == 6940 or spellName == "Hand of Sacrifice" then BA.used[6940][srcName] = GetTime() end
end)
BA.OnHopCast = function(src, spell) BA.used[spell or HOP][src] = GetTime() end

-- ---------- test ----------
-- Pretend cues for about 20 seconds, on you, and one warning. Sends nothing.
-- (/ba roll tests the roll window.)
function BA:Test()
    local now, who = GetTime(), me()
    local mate = "Tankname"
    for i = 1, GetNumRaidMembers() do
        local n = GetRaidRosterInfo(i)
        if n and n ~= who then mate = n break end
    end
    local function cue(k, eta, t)
        t.key, t.at, t.window, t.from, t.cid = "test" .. k, now + eta, t.window or 8, "test", 36597
        self.cues[t.key] = t
    end
    cue(1, 4, { spell = 10278, h = "HoP", g = mate, l = "Ooze #1", x = "Hand of Protection on " .. mate })
    cue(2, 7.9, { spell = 31821, aura = 48943, h = "AM", l = "Infest #1", x = "Aura Mastery (Shadow Resistance Aura)" })
    cue(3, 12, { spell = 64205, h = "DSac", l = "Infest #4", x = "Divine Sacrifice" })
    cue(4, 18, { spell = 32182, h = "Hero", q = "Ranged DPS", l = "Pull", x = "stand in the centre", window = 20 })
    self.warns.test = { kind = "test", from = now + 2, to = now + 7 }
    self.current = self.current or 36597
    self.testUntil = now + 21
    self:Print("Test: four pretend calls and a range warning for about 20 seconds. Nothing is sent.")
end

-- ---------- wiring ----------
BA:RegisterEvent("ADDON_LOADED")
BA:RegisterEvent("PLAYER_LOGIN")
BA:RegisterEvent("CHAT_MSG_ADDON")
BA:RegisterEvent("PLAYER_REGEN_ENABLED")
BA:RegisterEvent("RAID_ROSTER_UPDATE")
BA:SetScript("OnEvent", function(self, event, a1, a2, a3, a4)
    if event == "ADDON_LOADED" and a1 == "Bastion" then
        self:DB()
    elseif event == "PLAYER_LOGIN" then
        self:CacheItems()
        if self.UI then self.UI:Build() end
        self.hiAt = GetTime() + 15      -- the guild "hi", once the login burst is over
    elseif event == "PLAYER_REGEN_ENABLED" then
        self.alerted = {}
        self.firstSeen, self.afterFired = {}, {}
        self.manaFired = {}
        if self.outdatedLater then self:OutdatedBanner() end
    elseif event == "RAID_ROSTER_UPDATE" then
        if GetNumRaidMembers() == 0 then self.hiSent.RAID = nil
        elseif not self.hiSent.RAID then self.hiRaidAt = self.hiRaidAt or (GetTime() + 3) end
    elseif event == "CHAT_MSG_ADDON" then
        if self.Roll and self.Roll.PREFIXES[a1] then
            local ok, err = pcall(self.Roll.OnMessage, self.Roll, a1, a2, a4)
            if not ok then self:Print("|cffff5050roll error|r %s", tostring(err)) end
            return
        end
        if a1 ~= self.PREFIX then return end
        local module, cmd, body = (a2 or ""):match("^([^:]+):([^:]+):(.*)$")
        if module == "assign" and cmd == "png" then
            -- "who has Bastion?" from the raid leader / an assistant: answer with our version
            if a4 ~= me() and self:Allowed(a4) then
                SendAddonMessage(self.PREFIX, "assign:pong:v=" .. self.VERSION, "WHISPER", a4)
            end
            return
        end
        if module == "assign" and cmd == "pong" then self:OnPong(a4, self.Decode(body)); return end
        if module == "assign" and cmd == "hi" then self:OnHi(a4, self.Decode(body), a3); return end
        if module == "assign" and cmd == "oz" then self:OnOz(a4, body); return end
        if module ~= "assign" or cmd == "ack" then return end
        local allowed, why = self:Allowed(a4)
        self:Heard(a4, allowed, why)
        if not allowed then return end
        local p = self.Decode(body)
        local ok, err = pcall(function()
            if cmd == "b" then self:OnBegin(p, a4)
            elseif cmd == "r" then self:OnRule(p, a4)
            elseif cmd == "p" then self:OnPeople(p, a4)
            elseif cmd == "e" then self:OnEnd(p, a4)
            elseif cmd == "c" then self:OnCue(p, a4) end
        end)
        if not ok then self:Print("|cffff5050error|r %s", tostring(err)) end
    end
end)

-- the clock: cues, alerts, warnings, the window
local tick = CreateFrame("Frame")
tick:SetScript("OnUpdate", function(f, el)
    f.acc = (f.acc or 0) + el
    if f.acc < 0.1 then return end
    f.acc = 0
    local now = GetTime()
    if BA.hiAt and now >= BA.hiAt then BA.hiAt = nil; BA:SayHi("GUILD") end
    if BA.hiRaidAt and now >= BA.hiRaidAt then BA.hiRaidAt = nil; BA:SayHi("RAID") end
    if next(BA.hiReply) then BA:HiTick(now) end
    local cues = BA:LiveCues(now)
    for _, c in ipairs(BA:ReadyRows(now)) do cues[#cues + 1] = c end
    for _, c in ipairs(cues) do BA:Alert(c, now) end
    for sender, inc in pairs(incoming) do
        if inc.last and now - inc.last > 8 and next(inc.rules) then BA:Finish(inc, sender, false) end
    end
    if BA.whoAt and now - BA.whoAt > 4 then BA:WhoReport() end
    f.wacc = (f.wacc or 0) + 1
    if f.wacc >= 2 then
        f.wacc = 0
        BA.warnText, BA.warnIcon = BA:CheckWarnings(now)
        BA:HopTick(now)
        if UnitAffectingCombat("player") then BA:PPTick(now) end
        if BA.bpc.closeAt and now - BA.bpc.closeAt >= 0.6 then BA:VortexYell() end
        BA:AfterTick(now)
        if not BA.onWatchAt or now - BA.onWatchAt >= 1 then BA.onWatchAt = now; BA:RebuildOnWatch() end
        BA:DecTick(now)
    end
    if BA.UI then BA.UI:Update(cues, now) end
    if BA.UI and BA.UI.UpdateBuddy then BA.UI:UpdateBuddy(now) end
end)
BA.ticker = tick

-- ---------- escape warnings: "Defile on you" and the like ----------
-- 30 Nov: "add warnings on people that get Defile on them (DBM makes them say
-- 'Defile on me'), find the same trigger ... for mage Blink, for druid Cat
-- Form Dash, with the spell icon heartbeating ... no mobility: Nitro Boosts".
--
-- Trigger: DBM's own "on you" special warning. DBM fires the callback
-- DBM_Announce(text, icon, type, spellId, modId, special) on the player it
-- targets (DBM-Core.lua, the SpecialWarning Show). Without DBM, the Lich King's
-- Defile and Shadow Trap are caught the way DBM does it: his target right after
-- the cast starts; Necrotic Plague by the debuff on you.
-- Spell ids are DBM-Icecrown's own (the Special Warning definitions).
BA.ESCAPE = {
    [72762] = { text = "DEFILE ON YOU: GET OUT, TO HIS LEFT OR RIGHT", move = true, secs = 4 },          -- LichKing.lua
    [73539] = { text = "SHADOW TRAP ON YOU: MOVE OUT", move = true, secs = 4 },                          -- LichKing.lua (heroic)
    [70337] = { text = "NECROTIC PLAGUE ON YOU: GO TO THE SHAMBLING HORROR FOR THE DISPEL", move = true, secs = 6, aura = "Necrotic Plague" },
    [69103] = { text = "ICE SPHERE ON YOU: MOVE AWAY FROM PEOPLE, NOT FAR", move = true, secs = 4 },     -- LichKing.lua
    [68983] = { text = "GET OUT OF REMORSELESS WINTER", move = true, secs = 3 },                         -- gtfo
    [71426] = { text = "SHADE ON YOU: RUN AWAY FROM THE GROUP", move = true, secs = 5 },                 -- Deathwhisper.lua
    [71001] = { text = "GET OUT OF DEATH AND DECAY", move = true, secs = 3 },                            -- gtfo
    [71236] = { text = "DARK MARTYRDOM: MELEE RUN OUT", move = true, secs = 4 },
    [69146] = { text = "GET OUT OF THE COLDFLAME", move = true, secs = 3 },                              -- Marrowgar gtfo
    [72037] = { text = "SHOCK VORTEX ON YOU: MOVE AWAY FROM PEOPLE", move = true, secs = 4 },            -- BPCouncil.lua
    [72040] = { text = "EMPOWERED FLAMES ON YOU: RUN, KITE THE FIREBALL", move = true, secs = 6 },
    -- Putricide (user, 30 Nov): the GREEN ooze (Volatile Ooze, npc 37697, debuff Volatile Ooze
    -- Adhesive) you drop when it is 30 yards close: Feign Death, Shadowmeld, bubble, HoP,
    -- Blink / Ice Block. The RED one (Gas Cloud, npc 37562, debuff Gaseous Bloat) you run from.
    [70447] = { text = "GREEN OOZE ON YOU", drop = true, npc = 37697, secs = 12, aura = "Volatile Ooze Adhesive" },
    [70672] = { text = "RED OOZE ON YOU: RUN FROM IT", move = true, secs = 10, aura = "Gaseous Bloat" },
    [72833] = { text = "RED OOZE ON YOU: RUN FROM IT", move = true, secs = 10, aura = "Gaseous Bloat", same = 70672 },
    [71340] = { text = "LINKED: STACK WITH YOUR LINK PARTNERS", move = false, secs = 5 },                 -- Lanathel.lua
    [71266] = { text = "GET OUT OF THE FLAMES", move = true, secs = 3 },                                 -- Swarming Shadows gtfo
    -- 1 Dec: Swarming Shadows on you (Lana'thel's cast 71264 names the target [LOG 27 Nov]): skip it
    -- with an immunity, or run the flames to your spot (the leader's saved path) with your mobility / Nitro
    [71264] = { text = "SWARMING SHADOWS ON YOU", skip = true, move = true, secs = 7, aura = "Swarming Shadows" },
    [70126] = { text = "FROST BEACON ON YOU: GO TO YOUR TOMB SPOT (2, 2, 2, WELL SPACED)", move = true, secs = 6 }, -- Sindragosa.lua
    [70123] = { text = "BLISTERING COLD: GET OUT OF HER RANGE", move = true, secs = 5 },
    [71179] = { text = "GET OUT OF THE COLUMN OF FROST", move = true, secs = 3 },                        -- Valithria gtfo
}

-- How each class gets out, best first. Paladins, priests and death knights
-- have nothing fast in 3.3.5: they get Nitro Boosts when the boots have them.
BA.ESCAPE_SPELLS = {
    MAGE    = { { 1953, "BLINK" } },
    DRUID   = { { 33357, "CAT FORM + DASH" } },
    ROGUE   = { { 11305, "SPRINT" } },
    HUNTER  = { { 781, "DISENGAGE" }, { 5118, "ASPECT OF THE CHEETAH" } },
    WARLOCK = { { 48020, "DEMONIC CIRCLE: TELEPORT" } },
    SHAMAN  = { { 2645, "GHOST WOLF" } },
    WARRIOR = { { 3411, "INTERVENE A RAIDER OUTSIDE" } },
}
BA.NITRO = 54861   -- the Nitro Boosts use (engineering boot tinker)

-- Dropping the green ooze: what takes you off its list. Rogues' Vanish is my
-- addition (the user listed Feign Death, Shadowmeld, bubble, HoP, Blink / Ice Block).
BA.DROP_SPELLS = {
    HUNTER  = { { 5384, "FEIGN DEATH" } },
    PALADIN = { { 642, "DIVINE SHIELD" }, { 10278, "HAND OF PROTECTION ON YOURSELF" } },
    MAGE    = { { 1953, "BLINK" }, { 45438, "ICE BLOCK" } },          -- 1 Dec: "Blink > Ice Block"
    PRIEST  = { { 586, "FADE" } },
    ROGUE   = { { 26889, "VANISH" } },
}
BA.SHADOWMELD = 58984   -- night elves of any class
-- Skipping Swarming Shadows (the user, 30 Nov: bubble / AMS / Ice Block; rogues Cloak of Shadows)
BA.SKIP_SPELLS = {
    PALADIN     = { { 642, "DIVINE SHIELD TO SKIP IT" } },
    MAGE        = { { 45438, "ICE BLOCK TO SKIP IT" } },
    ROGUE       = { { 31224, "CLOAK OF SHADOWS TO SKIP IT" } },
    DEATHKNIGHT = { { 48707, "ANTI-MAGIC SHELL TO SKIP IT" } },
}

-- true when the spell is in your spellbook, off cooldown and usable now
-- 1 Dec: Divine Shield, Divine Protection and Hand of Protection cannot go on someone with
-- Forbearance (2 min after one of them) or the Avenging Wrath Marker (30 s after Wings)
BA.BUBBLES = { [642] = true, [498] = true, [10278] = true, [1022] = true, [5599] = true }
function BA.Unbubbleable(unit)
    return UnitDebuff(unit, "Forbearance") or UnitDebuff(unit, "Avenging Wrath Marker")
end
local function ready(id)
    local name = GetSpellInfo(id)
    if not name then return false end
    if BA.BUBBLES[id] and BA.Unbubbleable("player") then return false end
    local start, dur = GetSpellCooldown(name)
    if start == nil then return false end                       -- not in your spellbook
    if start > 0 and dur > 1.6 and start + dur - GetTime() > 0.5 then return false end
    if IsUsableSpell then
        local usable = IsUsableSpell(name)
        -- Dash needs Cat Form, Intervene Defensive Stance: still worth showing for Dash
        if not usable and id ~= 33357 then return false end
    end
    return true
end

BA.SpellReady = ready
function BA:NitroReady()
    local link = GetInventoryItemLink("player", 8)
    if not link or not GetItemSpell then return false end
    local spell = GetItemSpell(link)
    if spell ~= GetSpellInfo(self.NITRO) and spell ~= "Nitro Boosts" then return false end
    local start, dur = GetInventoryItemCooldown("player", 8)
    return not (start and start > 0 and start + dur - GetTime() > 0.5)
end

-- The way out for you right now: icon, words. nil when there is none.
-- drop = true: something that drops the green ooze first; nothing like that: run.
function BA:EscapeFor(drop, skip)
    local _, cls = UnitClass("player")
    if skip then
        for _, s in ipairs(self.SKIP_SPELLS[cls] or {}) do
            if ready(s[1]) then local _, _, tex = GetSpellInfo(s[1]); return tex, s[2], true end
        end
    end
    if drop then
        for _, s in ipairs(self.DROP_SPELLS[cls] or {}) do
            if ready(s[1]) then local _, _, tex = GetSpellInfo(s[1]); return tex, s[2], true end
        end
        if ready(self.SHADOWMELD) then local _, _, tex = GetSpellInfo(self.SHADOWMELD); return tex, "SHADOWMELD (DO NOT LEAVE IT)", true end
    end
    for _, s in ipairs(self.ESCAPE_SPELLS[cls] or {}) do
        if ready(s[1]) then
            local _, _, tex = GetSpellInfo(s[1])
            return tex, s[2]
        end
    end
    if self:NitroReady() then
        local _, _, tex = GetSpellInfo(self.NITRO)
        return tex or GetInventoryItemTexture("player", 8), "NITRO BOOSTS"
    end
end

BA.escLast = {}
function BA:Escape(spellId, why)
    local e = self.ESCAPE[spellId]
    if not e or self:DB().escape == false then return end
    local now = GetTime()
    if e.same then spellId = e.same; e = self.ESCAPE[spellId] end
    if self.escLast[spellId] and now - self.escLast[spellId] < 3 then return end
    self.escLast[spellId] = now
    local tex, how, drops
    if e.move or e.drop then tex, how, drops = self:EscapeFor(e.drop, e.skip) end
    self.esc = { text = e.text, how = how, drops = drops, npc = e.npc, tex = tex or select(3, GetSpellInfo(spellId)),
                 untilT = now + (e.secs or 4), aura = e.aura, id = spellId, start = now }
    if e.drop then self.esc.text = self:DropText(self.esc) end
    if e.skip then self:SwarmEscape(self.esc, drops) end
    if spellId == 70126 and self:IsNightElf() and self.SpellReady and self.SpellReady(self.SHADOWMELD) then
        self.esc.how = "NIGHT ELF: SHADOWMELD AT 1 SECOND LEFT SKIPS THE TOMB"
    end
    PlaySound("RaidWarning")
    if self.UI and self.UI.ShowEscape then self.UI:ShowEscape(self.esc) end
end

-- The green ooze: is it within `yards` of you? true / false / nil (nobody targets it, so
-- its range cannot be read). 1 Dec: press your way out at 25 yards (was 30).
BA.DROP_YARDS = 25
function BA:OozeUnit(npc)
    local function hit(u) return UnitExists(u) and self.NpcId(UnitGUID(u)) == npc end
    local units = { "target", "focus", "mouseover" }
    for i = 1, GetNumRaidMembers() do units[#units + 1] = "raid" .. i .. "target" end
    for _, u in ipairs(units) do if hit(u) then return u end end
end
function BA:OozeNear(npc, yards)
    local u = self:OozeUnit(npc)
    if not u then return nil end
    local r = self:InRange(u, yards or self.DROP_YARDS)
    if r == nil then return CheckInteractDistance(u, 4) and nil or false end   -- 28 yards: at least "not yet"
    return r
end
function BA:DropText(x)
    local near = x.npc and self:OozeNear(x.npc, self.DROP_YARDS)
    if not x.drops then
        return near and "GREEN OOZE CLOSE: RUN, THE HoP IS COMING" or "GREEN OOZE ON YOU: KEEP AWAY FROM IT, THE HoP IS COMING"
    end
    if near then return "GREEN OOZE CLOSE: PRESS IT NOW" end
    if near == false then return "GREEN OOZE ON YOU: PRESS IT WHEN IT IS 25 YARDS CLOSE" end
    return "GREEN OOZE ON YOU: PRESS IT WHEN IT GETS CLOSE (25 YARDS)"
end

-- DBM's callback: only its special warnings (the "on you" ones)
function BA:HookDBM()
    if self.dbmHooked or not (DBM and DBM.RegisterCallback) then return end
    self.dbmHooked = true
    DBM:RegisterCallback("DBM_Announce", function(_, text, icon, kind, spellId, modId, special)
        local id = tonumber(spellId) or 0
        -- DBM's "Swarming Shadows on you" and its flames gtfo share 71266: the "you" one is ours (71264)
        if id == 71266 and kind ~= "gtfo" and UnitDebuff("player", "Swarming Shadows") then id = 71264 end
        if special and BA.ESCAPE[id] then BA:Escape(id, "dbm") end
    end)
    -- DBM's bars: which spell comes when (Blood Princes: the Holy's DSac stays quiet near a vortex)
    if DBM.RegisterCallback then
        DBM:RegisterCallback("DBM_TimerStart", function(_, id, msg, timer, icon, simpType, spellId)
            if id then BA.dbmBars[id] = { spell = tonumber(spellId), ends = GetTime() + (tonumber(timer) or 0) } end
        end)
        DBM:RegisterCallback("DBM_TimerUpdate", function(_, id, elapsed, total)
            local b = id and BA.dbmBars[id]
            if b and tonumber(elapsed) and tonumber(total) then b.ends = GetTime() + total - elapsed end
        end)
        DBM:RegisterCallback("DBM_TimerStop", function(_, id) if id then BA.dbmBars[id] = nil end end)
    end
end

-- Without DBM: who the Lich King targets just after Defile / Shadow Trap starts
BA.scan = nil
function BA:OnCombatLog(_, ev, _, srcName, _, _, dstName, _, spellId, spellName)
    -- 1 Dec: your own casts, for the "you have not cast it yet" flash
    if ev == "SPELL_CAST_SUCCESS" and srcName and srcName == me() and spellName then
        self.myCasts[spellName] = GetTime()
    end
    if ev == "SPELL_CAST_SUCCESS" and (spellId == 71264 or spellName == "Swarming Shadows") then
        BA:OnSwarmCast(dstName, GetTime())
        return
    end
    if ev ~= "SPELL_CAST_START" then return end
    if spellId == 72762 or spellId == 73539 then
        self.scan = { id = spellId, untilT = GetTime() + 0.6 }
    end
end
function BA:ScanTick()
    local s = self.scan
    if s then
        if GetTime() > s.untilT then self.scan = nil
        else
            local u = self:FindBoss(36597)
            if u and UnitIsUnit(u .. "target", "player") then
                self.scan = nil
                self:Escape(s.id, "scan")
            end
        end
    end
    -- the debuffs themselves, for raiders without DBM (Necrotic Plague: DBM notes it
    -- has no SPELL_AURA_APPLIED; the oozes: their debuffs on you)
    self.had = self.had or {}
    for name, id in pairs(self.AURA_TRIGGERS) do
        if UnitDebuff("player", name) then
            if not self.had[name] then self.had[name] = true; self:Escape(id, "aura") end
        else
            self.had[name] = nil
        end
    end
end
-- 1 Dec: Night Elves skip Sindragosa's Ice Tomb with Shadowmeld just before the Frost Beacon ends
function BA:IsNightElf()
    -- (not "UnitRace and UnitRace()": that keeps only the first value, the race's display name)
    if not UnitRace then return false end
    local _, race = UnitRace("player")
    return race == "NightElf"
end
function BA:BeaconShadowmeld(now)
    if not self:IsNightElf() then return end
    local name, _, _, _, _, _, expires = UnitDebuff("player", "Frost Beacon")
    if not name then self.meldPulsed = nil return end
    if self.meldPulsed or not (self.SpellReady and self.SpellReady(self.SHADOWMELD)) then return end
    local left = (tonumber(expires) or 0) - now
    if expires and left > 0 and left <= 1.2 then
        self.meldPulsed = true
        PlaySound("RaidWarning")
        self:Pulse({ kind = "pulse", arg = tostring(self.SHADOWMELD), to = now + 2, text = "SHADOWMELD NOW: SKIP THE ICE TOMB" })
    end
end
BA.AURA_TRIGGERS = { ["Necrotic Plague"] = 70337, ["Volatile Ooze Adhesive"] = 70447, ["Gaseous Bloat"] = 70672,
                     ["Swarming Shadows"] = 71264 }

local escEvents = CreateFrame("Frame")
escEvents:RegisterEvent("PLAYER_LOGIN")
escEvents:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
escEvents:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then BA:HookDBM()
    else BA:OnCombatLog(...) end
end)
local escTick = CreateFrame("Frame")
escTick:SetScript("OnUpdate", function(f, el)
    f.acc = (f.acc or 0) + el
    if f.acc < 0.05 then return end
    f.acc = 0
    if not UnitAffectingCombat("player") and not BA.escTest then return end
    BA:ScanTick()
    BA:BeaconShadowmeld(GetTime())
end)
BA.escTick = escTick
