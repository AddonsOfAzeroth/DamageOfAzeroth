-- Damage of Azeroth by DinX: fight history.
-- When a fight ends, Blizzard's meter (C_DamageMeter) is read once and kept:
-- duration, everyone's damage and healing, and your own spells. During the
-- fight your damage is sampled every second for the curve, as long as the
-- client shows it (it can hide the numbers in combat; then there is no curve).
local _, ns = ...
local DoA = ns.DoA
local L = DoA.L
local Safe, Open = DoA.Safe, DoA.Open

local H = DoA:NewModule("History")

local TYPES = { damage = "DamageDone", healing = "HealingDone" }

local function api()
	return C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and Enum and Enum.DamageMeterType
		and Enum.DamageMeterSessionType
end

local function current(kind)
	if not api() then return end
	local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current,
		Enum.DamageMeterType[TYPES[kind]])
	if ok and Open(s) then return s end
end

local function groupType()
	if IsInRaid() then return "raid" end
	if IsInGroup() then return "party" end
	return "solo"
end
H.GroupType = groupType

-- your own entry in a session, or nil (also when it is hidden)
local function mine(s)
	if not (s and Open(s.combatSources)) then return end
	for _, src in ipairs(s.combatSources) do
		if Open(src) and Safe(src.isLocalPlayer, false) == true then return src end
	end
end

---------------------------------------------------------------------------
-- During the fight
---------------------------------------------------------------------------
local fight -- the running fight, or nil

-- your own entry asked by your GUID: readable in combat on some clients,
-- where the group list hides who is who
local function mySource(kind)
	if not (api() and C_DamageMeter.GetCombatSessionSourceFromType) then return end
	local ok, s = pcall(C_DamageMeter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current,
		Enum.DamageMeterType[TYPES[kind]], UnitGUID("player"))
	if ok and Open(s) then return s end
end
H.MySource = mySource

-- one second of one kind (damage or healing): the total and each spell's
-- total so far; returns the total, or nil when the client hides it
local function readInto(live, src)
	local v = src and Safe(src.totalAmount, nil)
	if not src then v = 0 end -- nothing of this kind yet
	if type(v) ~= "number" then
		live.secret = true
		return
	end
	local n = live.n + 1
	live.n = n
	live.totals[n] = v
	if src and Open(src.combatSpells) then
		for _, sp in ipairs(src.combatSpells) do
			local id, total = Open(sp) and Safe(sp.spellID, nil), Open(sp) and Safe(sp.totalAmount, nil)
			if type(id) == "number" and type(total) == "number" then
				live.spells[id] = live.spells[id] or {}
				live.spells[id][n] = total
			end
		end
	end
	return v
end

---------------------------------------------------------------------------
-- What you fought (for the bestiary outside the game): every NPC you
-- target in the fight, its level and type, and whether it died; your own
-- lowest health; the XP the fight gave. Plain unit functions only, no
-- combat log; a value the client hides is simply not kept.
---------------------------------------------------------------------------
local MAX_TARGETS = 20

local function healthPct()
	if not (UnitHealth and UnitHealthMax) then return end
	local hp, max = Safe(UnitHealth("player"), nil), Safe(UnitHealthMax("player"), nil)
	if type(hp) == "number" and type(max) == "number" and max > 0 then
		return math.floor(hp / max * 1000 + 0.5) / 10
	end
end

-- the target, when it is an NPC you can attack (players are never kept)
local function npcTarget()
	if not (UnitExists and UnitIsPlayer and UnitLevel) then return end
	if not Safe(UnitExists("target"), false) then return end
	if Safe(UnitIsPlayer("target"), true) ~= false then return end
	if Safe(UnitCanAttack("player", "target"), false) ~= true then return end
	local name = Safe(UnitName("target"), nil)
	if type(name) ~= "string" then return end
	local level = Safe(UnitLevel("target"), nil)
	local class = UnitClassification and Safe(UnitClassification("target"), nil)
	return name, type(level) == "number" and level or nil, type(class) == "string" and class or nil
end

local function noteTarget()
	if not fight then return end
	local name, level, class = npcTarget()
	if not name then return end
	local e = fight.seen[name]
	if not e then
		if #fight.targets >= MAX_TARGETS then return end
		e = { n = name }
		fight.seen[name] = e
		fight.targets[#fight.targets + 1] = e
	end
	e.l, e.c = level or e.l, class or e.c
	if UnitIsDead and Safe(UnitIsDead("target"), false) == true then e.d = 1 end
end
H.NoteTarget = noteTarget

local function noteHealth()
	local hp = fight and healthPct()
	if hp and (not fight.hpMin or hp < fight.hpMin) then fight.hpMin = hp end
end

---------------------------------------------------------------------------
-- For the analysis afterwards: your mana, your group (by unit, never by
-- name: class, level, role, health and mana per second, aggro, deaths), the
-- mana cost and the target of each cast, casts that were broken off, and
-- every other kind Blizzard's meter offers (damage taken, absorbs, ...).
-- Plain unit functions only; a value the client hides is kept as false.
---------------------------------------------------------------------------
local UNITS = { "player", "party1", "party2", "party3", "party4" }
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0

local function num(v) v = Safe(v, nil) return type(v) == "number" and v or nil end

-- a unit's health and mana in percent (one decimal for health), or nil
local function pct(cur, max)
	cur, max = num(cur), num(max)
	if cur and max and max > 0 then return math.floor(cur / max * 1000 + 0.5) / 10 end
end
local function unitHp(u) return UnitHealth and pct(UnitHealth(u), UnitHealthMax(u)) end
local function unitMp(u)
	if not (UnitPower and UnitPowerMax) then return end
	if UnitPowerType and num(UnitPowerType(u)) ~= MANA then return end
	return pct(UnitPower(u, MANA), UnitPowerMax(u, MANA))
end

-- your mana: amount and maximum
local function manaNow()
	if not (UnitPower and UnitPowerMax) then return end
	local p, m = num(UnitPower("player", MANA)), num(UnitPowerMax("player", MANA))
	if p and m and m > 0 then return p, m end
end

local function exists(u) return UnitExists and Safe(UnitExists(u), false) == true end

-- the group at the start of the fight
local function partySnapshot()
	local out = {}
	for _, u in ipairs(UNITS) do
		if exists(u) then
			local class = UnitClass and Safe(select(2, UnitClass(u)), nil)
			out[u] = {
				class = type(class) == "string" and class or nil,
				level = UnitLevel and num(UnitLevel(u)) or nil,
				role = UnitGroupRolesAssigned and Safe(UnitGroupRolesAssigned(u), nil) or nil,
				hpMax = UnitHealthMax and num(UnitHealthMax(u)) or nil,
				hp0 = unitHp(u), mp0 = unitMp(u),
				hp = {}, mp = {}, aggro = 0,
			}
		end
	end
	return out
end

-- every second: health, mana, aggro and death of each group member
local function noteParty()
	if not (fight and fight.party) then return end
	for u, e in pairs(fight.party) do
		local n = #e.hp + 1
		if exists(u) then
			local hp, mp = unitHp(u), unitMp(u)
			e.hp[n] = hp or false
			e.mp[n] = mp or false
			if hp and (not e.hpMin or hp < e.hpMin) then e.hpMin = hp end
			if UnitThreatSituation then
				local th = num(UnitThreatSituation(u))
				if th and th >= 2 then e.aggro = e.aggro + 1 end -- has aggro on something
			end
			if UnitIsDeadOrGhost and Safe(UnitIsDeadOrGhost(u), false) == true and not e.died then e.died = n end
		else
			e.hp[n], e.mp[n] = false, false
		end
	end
end

-- every second: your mana
local function noteMana()
	if not fight then return end
	local p = manaNow()
	fight.manaTl[#fight.manaTl + 1] = p or false
	if p and (not fight.manaMin or p < fight.manaMin) then fight.manaMin = p end
end

-- the unit a cast went to, from the name the client gives (players by unit only)
local function unitByName(n)
	n = Safe(n, nil)
	if type(n) ~= "string" or n == "" then return end
	n = n:match("^[^%-]+")
	for _, u in ipairs(UNITS) do
		if exists(u) and Safe(UnitName(u), nil) == n then return u end
	end
	if exists("target") and Safe(UnitName("target"), nil) == n and Safe(UnitIsPlayer("target"), true) == false then
		return "npc"
	end
	return "other"
end

local function manaCost(id)
	local get = C_Spell and C_Spell.GetSpellPowerCost or GetSpellPowerCost
	if not get then return end
	local ok, costs = pcall(get, id)
	if not (ok and Open(costs)) then return end
	for _, c in ipairs(costs) do
		if Open(c) and num(c.type) == MANA then return num(c.cost) end
	end
end

-- your stats when the fight starts (out of combat they are readable)
local function myStats()
	local s = {}
	if UnitStat then
		s.int = num(select(2, UnitStat("player", 4)))
		s.spi = num(select(2, UnitStat("player", 5)))
	end
	if GetManaRegen then
		local base, casting = GetManaRegen()
		s.regen, s.regenCasting = num(base), num(casting)
	end
	if GetSpellBonusHealing then s.heal = num(GetSpellBonusHealing()) end
	if GetSpellCritChance then s.crit = num(GetSpellCritChance(2)) end
	return s
end

local lastEnd -- { at = time(), mana = amount } of the previous fight

local function xpNow()
	local xp, max = Safe(UnitXP and UnitXP("player"), nil), Safe(UnitXPMax and UnitXPMax("player"), nil)
	if type(xp) == "number" and type(max) == "number" and max > 0 then return xp, max end
end

-- XP since the start of the fight (a level-up in between counts too)
local function xpGained(f)
	local xp = xpNow()
	if not (xp and f.xp0) then return end
	local lvl = Safe(UnitLevel("player"), nil)
	if type(lvl) ~= "number" or lvl == f.level then return math.max(0, xp - f.xp0) end
	if lvl == (f.level or 0) + 1 then return math.max(0, f.xpMax0 - f.xp0) + xp end
end

-- every second: damage and healing so far (when readable)
local function sample()
	if not fight then return end
	pcall(noteHealth)
	pcall(noteTarget)
	pcall(noteMana)
	pcall(noteParty)
	local v = readInto(fight.live, mySource("damage") or mine(current("damage")))
	readInto(fight.liveHeal, mySource("healing"))
	if v then
		fight.samples[#fight.samples + 1] = v
	else
		fight.hidden = true
		fight.samples[#fight.samples + 1] = false -- keeps the timeline
	end
end

-- measured timeline from the samples: damage per second, total and per spell
-- (the 5 biggest and the rest), in the same shape as H.Timeline
local function fromLive(live)
	local n = live.n
	local timeline = {}
	for i = 1, n do timeline[i] = math.max(0, live.totals[i] - (live.totals[i - 1] or 0)) end
	local order = {}
	for id, t in pairs(live.spells) do
		local last = 0
		for i = 1, n do if t[i] then last = t[i] end end
		order[#order + 1] = { id = id, final = last }
	end
	table.sort(order, function(a, b) return a.final > b.final end)
	local stack = {}
	for k, o in ipairs(order) do
		local e = k <= 5 and { id = o.id, s = {} } or stack[6]
		if not e then
			e = { other = true, s = {} }
			for i = 1, n do e.s[i] = 0 end
		end
		local t, prev = live.spells[o.id], 0
		for i = 1, n do
			local cur = t[i] or prev
			e.s[i] = (k <= 5 and 0 or e.s[i]) + math.max(0, cur - prev)
			prev = cur
		end
		stack[math.min(k, 6)] = e
	end
	return timeline, stack
end

-- the running fight as a chart can draw it, or nil (hidden numbers / too early)
-- kind: "damage" (default) or "healing"
function H.LiveFight(kind)
	local live = fight and (kind == "healing" and fight.liveHeal or fight.live)
	if not live or live.secret or live.n < 2 then return end
	local timeline, stack = fromLive(live)
	local total = live.totals[live.n]
	return { timeline = timeline, stack = stack, duration = live.n, total = total, dps = total / live.n,
		perSecond = kind == "healing" and "HPS" or "DPS" }
end

-- a saved fight seen as damage (itself) or as healing, in the shape the charts use
function H.View(f, kind)
	if kind ~= "healing" then return f end
	return { timeline = f.healTimeline, stack = f.healStack, duration = f.duration, total = f.myHealing,
		casts = f.casts, perSecond = "HPS" }
end

-- Your own casts are not hidden: they give the timeline its moments.
-- { t = seconds into the fight, id = spellID, d = channel seconds }
local lastCast -- the cast just before combat (the pull) belongs to the fight
local sentTo, sentCount = {}, 0 -- castGUID -> unit the cast went to

local function onSent(target, guid)
	guid = Safe(guid, nil)
	if type(guid) ~= "string" then return end
	if sentCount > 50 then sentTo, sentCount = {}, 0 end
	sentTo[guid] = unitByName(target)
	sentCount = sentCount + 1
end

local function onCast(id, channel, guid)
	id = Safe(id, nil)
	if type(id) ~= "number" then return end
	guid = Safe(guid, nil)
	local on = guid and sentTo[guid]
	if guid then sentTo[guid] = nil end
	local now = GetTime()
	if not fight then
		lastCast = { at = now, id = id, on = on, m = manaCost(id) }
		return
	end
	local casts = fight.casts
	if #casts >= 400 then return end
	local t = now - fight.t0
	local prev = casts[#casts]
	-- a channel also reports a normal cast, before or after its start: keep one entry
	if prev and prev.id == id and t - prev.t < 0.3 then
		if channel then
			prev.channel = now
			return
		end
		if prev.channel then return end
	end
	casts[#casts + 1] = { t = math.floor(t * 10 + 0.5) / 10, id = id, channel = channel and now or nil,
		on = on, m = manaCost(id) }
end

-- a cast you broke off (moving, Escape) or that was interrupted
local function onInterrupted(id)
	id = Safe(id, nil)
	if not (fight and type(id) == "number") then return end
	if #fight.broken >= 100 then return end
	fight.broken[#fight.broken + 1] = { t = math.floor((GetTime() - fight.t0) * 10 + 0.5) / 10, id = id }
end

local function channelStop()
	local c = fight and fight.casts[#fight.casts]
	if c and c.channel then
		c.d = math.floor((GetTime() - c.channel) * 10 + 0.5) / 10
		c.channel = nil
	end
end

-- the spec Casters of Azeroth uses (when it is loaded)
local function mySpec()
	local ck = _G.CastersOfAzeroth
	if type(ck) == "table" and ck.GetSpec then
		local ok, _, key = pcall(ck.GetSpec, ck)
		if ok and type(key) == "string" then return key end
	end
end

local function start()
	local enemy = Safe(UnitName("target"), nil)
	if not (type(enemy) == "string" and Safe(UnitCanAttack("player", "target"), false)) then enemy = nil end
	if UnitIsPlayer and Safe(UnitIsPlayer("target"), false) == true then enemy = nil end -- other players' names are not kept
	local _, _, enemyLevel, enemyClass = pcall(npcTarget)
	local xp0, xpMax0 = xpNow()
	local now = GetTime()
	fight = {
		started = time(),
		t0 = now,
		group = groupType(),
		zone = Safe(GetRealZoneText and GetRealZoneText(), nil),
		enemy = enemy,
		enemyLevel = enemy and enemyLevel or nil, -- -1 = skull
		enemyClass = enemy and enemyClass or nil, -- normal, elite, rare, rareelite, worldboss, ...
		targets = {}, seen = {}, -- every NPC you targeted: { n = name, l = level, c = type, d = 1 died }
		hpMin = healthPct(),
		xp0 = xp0, xpMax0 = xpMax0,
		-- who fought: for a look at the saved fights outside the game
		class = UnitClass and select(2, UnitClass("player")) or nil,
		level = UnitLevel and Safe(UnitLevel("player"), nil) or nil,
		spec = mySpec(),
		samples = {},
		casts = {},
		live = { n = 0, totals = {}, spells = {} },
		liveHeal = { n = 0, totals = {}, spells = {} },
		manaTl = {}, broken = {},
	}
	local f = fight
	f.mana0, f.manaMax = manaNow()
	f.manaMin = f.mana0
	if lastEnd then
		f.rest = time() - lastEnd.at -- seconds since the previous fight ended
		f.manaPrevEnd = lastEnd.mana
	end
	local ok, party = pcall(partySnapshot)
	if ok then f.party = party end
	local ok2, stats = pcall(myStats)
	if ok2 then f.stats = stats end
	pcall(noteTarget)
	if lastCast and now - lastCast.at < 2.5 then
		fight.casts[1] = { t = 0, id = lastCast.id, on = lastCast.on, m = lastCast.m }
	end
	lastCast = nil
	H.ticker = H.ticker or C_Timer.NewTicker(1, function() pcall(sample) end)
end

-- every other readable number or flag of an entry (overhealing, absorbed, ...
-- when the client gives them), for the analysis afterwards
local SKIP = { spellID = true, totalAmount = true, name = true, classFilename = true, isLocalPlayer = true }
local function extras(t)
	local x
	for k, v in pairs(t) do
		if type(k) == "string" and not SKIP[k] then
			v = Safe(v, nil)
			if type(v) == "number" or type(v) == "boolean" then
				x = x or {}
				x[k] = v
			end
		end
	end
	return x
end

-- names, classes and amounts of one session, readable after the fight
local function sources(s)
	local out = {}
	if not (s and Open(s.combatSources)) then return out end
	for _, src in ipairs(s.combatSources) do
		if Open(src) then
			local total = Safe(src.totalAmount, nil)
			local name = Safe(src.name, nil)
			if type(total) == "number" and type(name) == "string" then
				local okx, x = pcall(extras, src)
				out[#out + 1] = { name = name, class = Safe(src.classFilename, nil), total = total,
					me = Safe(src.isLocalPlayer, false) == true or nil, x = okx and x or nil }
			end
		end
	end
	table.sort(out, function(a, b) return a.total > b.total end)
	return out
end

-- your spells in one type of the meter (an Enum.DamageMeterType value)
local function spellsOf(meterType)
	local out = {}
	if not (api() and C_DamageMeter.GetCombatSessionSourceFromType and meterType) then return out end
	local guid = Safe(UnitGUID("player"), nil)
	if not guid then return out end
	local ok, s = pcall(C_DamageMeter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current,
		meterType, guid)
	if not (ok and Open(s) and Open(s.combatSpells)) then return out end
	for _, sp in ipairs(s.combatSpells) do
		if Open(sp) then
			local id, total = Safe(sp.spellID, nil), Safe(sp.totalAmount, nil)
			if type(id) == "number" and type(total) == "number" and total > 0 then
				local okx, x = pcall(extras, sp)
				out[#out + 1] = { id = id, total = total, x = okx and x or nil }
			end
		end
	end
	table.sort(out, function(a, b) return a.total > b.total end)
	return out
end

local function spells(kind)
	return spellsOf(api() and Enum.DamageMeterType[TYPES[kind]])
end

-- every type of Blizzard's meter beyond damage and healing: everyone's share
-- and your spells, e.g. DamageTaken, Absorbs, Dispels, Interrupts, Deaths
local function extraMeters()
	if not (api() and type(Enum.DamageMeterType) == "table") then return end
	local out
	for key, val in pairs(Enum.DamageMeterType) do
		if type(key) == "string" and key ~= TYPES.damage and key ~= TYPES.healing
			and not key:find("Dps") and not key:find("Hps") then
			local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType.Current, val)
			if ok and Open(s) then
				local src = sources(s)
				local mineSp = spellsOf(val)
				if #src > 0 or #mineSp > 0 then
					out = out or {}
					out[key] = { sources = src, spells = mineSp }
				end
			end
		end
	end
	return out
end

-- the meter's types on this client, kept once for the analysis
function H.MeterTypes()
	local out = {}
	if api() and type(Enum.DamageMeterType) == "table" then
		for key in pairs(Enum.DamageMeterType) do
			if type(key) == "string" then out[#out + 1] = key end
		end
		table.sort(out)
	end
	return out
end

-- after the fight: did the target die, your last health, did you die, the XP
function H.FinishMobData(f)
	local name = npcTarget()
	local e = name and f.seen and f.seen[name]
	if e and UnitIsDead and Safe(UnitIsDead("target"), false) == true then e.d = 1 end
	local first = f.enemy and f.seen and f.seen[f.enemy]
	if first and first.d then
		f.killed = 1
	elseif first and name == f.enemy then
		f.killed = 0 -- still targeted and alive
	end
	f.hpEnd = healthPct()
	if f.hpEnd and (not f.hpMin or f.hpEnd < f.hpMin) then f.hpMin = f.hpEnd end
	if UnitIsDeadOrGhost then f.died = Safe(UnitIsDeadOrGhost("player"), false) == true and 1 or 0 end
	f.xp = xpGained(f)
	f.xp0, f.xpMax0, f.seen = nil, nil, nil
	if f.targets and #f.targets == 0 then f.targets = nil end
end

local function finish()
	local f = fight
	fight = nil
	if H.ticker then H.ticker:Cancel() H.ticker = nil end
	if not f then return end
	local dmg, heal = current("damage"), current("healing")
	local dur = dmg and Safe(dmg.durationSeconds, nil)
	local manaEnd = manaNow()
	lastEnd = { at = time(), mana = manaEnd }
	if type(dur) ~= "number" or dur < 3 then return end -- a stray hit is not a fight
	f.manaEnd = manaEnd
	if manaEnd and (not f.manaMin or manaEnd < f.manaMin) then f.manaMin = manaEnd end
	local okm, meters = pcall(extraMeters)
	if okm then f.meters = meters end
	if f.party then
		for u, e in pairs(f.party) do
			if exists(u) then
				e.hpEnd, e.mpEnd = unitHp(u), unitMp(u)
				if UnitIsDeadOrGhost and Safe(UnitIsDeadOrGhost(u), false) == true and not e.died then
					e.died = #e.hp + 1
				end
			end
		end
	end
	if #f.broken == 0 then f.broken = nil end
	f.duration = dur
	f.damage = sources(dmg)
	f.healing = sources(heal)
	f.spells = spells("damage")
	f.healSpells = spells("healing")
	for _, c in ipairs(f.casts) do c.channel = nil end
	-- measured when the client showed your numbers, else estimated from your casts
	if not f.live.secret and f.live.n >= 3 then
		f.timeline, f.stack = fromLive(f.live)
		f.measured = true
	else
		f.timeline, f.stack = H.Timeline(f)
	end
	if not f.liveHeal.secret and f.liveHeal.n >= 3 then
		f.healTimeline, f.healStack = fromLive(f.liveHeal)
	else
		f.healTimeline, f.healStack = H.Timeline({ duration = f.duration, spells = f.healSpells, casts = f.casts })
	end
	f.live, f.liveHeal, f.t0 = nil, nil, nil
	pcall(H.FinishMobData, f)
	for _, r in ipairs(f.damage) do if r.me then f.myDamage = r.total end end
	for _, r in ipairs(f.healing) do if r.me then f.myHealing = r.total end end
	if not (f.myDamage or f.myHealing) then return end
	-- a curve needs most of the fight; this client usually hides it in combat
	local readable = 0
	for _, v in ipairs(f.samples) do if v then readable = readable + 1 end end
	if readable < math.max(5, #f.samples * 0.6) then f.samples = nil end
	local list = DoA.char.fights
	list[#list + 1] = f
	while #list > DoA.char.stats.keep do table.remove(list, 1) end
	-- the per-spell timeline is big: keep it for the last 30 fights
	for i = 1, #list - 30 do
		list[i].stack, list[i].healStack = nil, nil
		for _, e in pairs(list[i].party or {}) do e.hp, e.mp = nil, nil end
	end
	DoA:Fire("FIGHT", f)
end

---------------------------------------------------------------------------
-- Reading the saved fights
---------------------------------------------------------------------------
function H:List(filter)
	local out = {}
	for _, f in ipairs(DoA.char.fights) do
		if filter == "all" or f.group == filter then out[#out + 1] = f end
	end
	return out
end

function H.DPS(f) return f.myDamage and f.duration and f.duration > 0 and f.myDamage / f.duration or 0 end
function H.HPS(f) return f.myHealing and f.duration and f.duration > 0 and f.myHealing / f.duration or 0 end

-- DPS per second from the cumulative samples, smoothed over `window` seconds
function H.Curve(samples, window)
	if type(samples) ~= "table" then return end
	local readable = 0 -- older saved fights can hold a hidden fight with one number
	for _, v in ipairs(samples) do if v then readable = readable + 1 end end
	if readable < math.max(5, #samples * 0.6) then return end
	window = window or 5
	local out = {}
	for i = 1, #samples do
		local a, b = samples[math.max(1, i - window)], samples[i]
		local span = i - math.max(1, i - window)
		if a and b and span > 0 then out[i] = math.max(0, (b - a) / span) else out[i] = false end
	end
	return out
end

---------------------------------------------------------------------------
-- Timeline (an estimate): each spell's total after the fight, shared over its
-- casts; a DoT spread over its duration, a channel over the channel time;
-- damage without casts (melee, procs) spread over the whole fight.
---------------------------------------------------------------------------
local overCache = {}
local function overTime(id) -- "... over 18 sec" in the spell's tooltip
	if overCache[id] == nil then
		local sec = false
		if C_TooltipInfo and C_TooltipInfo.GetSpellByID then
			local ok, data = pcall(C_TooltipInfo.GetSpellByID, id)
			if ok and Open(data) and Open(data.lines) then
				for _, line in ipairs(data.lines) do
					local t = Open(line) and Safe(line.leftText, nil)
					local n = type(t) == "string" and t:lower():match("over (%d+%.?%d*) sec")
					if n then sec = tonumber(n) break end
				end
			end
		end
		overCache[id] = sec
	end
	return overCache[id] or nil
end
H.OverTime = overTime

local function name(id)
	return C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or (GetSpellInfo and GetSpellInfo(id)) or id
end

-- returns the total per second, and per spell: { { id = spellID, s = {...} }, ...,
-- { other = true, s = {...} } } for the 5 biggest spells and the rest
local STACKED = 5
function H.Timeline(f)
	local dur = math.min(600, math.ceil(f.duration or 0))
	if dur < 1 then return end
	local out, stack = {}, {}
	for i = 1, dur do out[i] = 0 end
	local cur -- the series the current spell adds to
	local function add(from, len, amount)
		from = math.max(0, math.min(dur - 1, from))
		len = math.min(len, dur - from)
		local first, last, per
		if len < 1 then
			first, last, per = math.floor(from), math.floor(from), amount
		else
			first, last, per = math.floor(from), math.floor(from + len - 0.001), amount / len
		end
		for s = first, last do
			out[s + 1] = out[s + 1] + per
			cur[s + 1] = cur[s + 1] + per
		end
	end
	for i, sp in ipairs(f.spells or {}) do -- biggest first
		if i <= STACKED or not stack[STACKED + 1] then
			local entry = i <= STACKED and { id = sp.id, s = {} } or { other = true, s = {} }
			for k = 1, dur do entry.s[k] = 0 end
			stack[#stack + 1] = entry
		end
		cur = stack[math.min(i, STACKED + 1)].s
		local mine = {}
		local spName = name(sp.id)
		for _, c in ipairs(f.casts or {}) do
			if c.id == sp.id or name(c.id) == spName then mine[#mine + 1] = c end
		end
		if #mine > 0 then
			local per = sp.total / #mine
			for _, c in ipairs(mine) do add(c.t, c.d or overTime(c.id) or 0, per) end
		else
			add(0, dur, sp.total)
		end
	end
	for i = 1, dur do out[i] = math.floor(out[i] + 0.5) end
	for _, e in ipairs(stack) do
		for i = 1, dur do e.s[i] = math.floor(e.s[i] + 0.5) end
	end
	return out, stack
end

-- /doa check: what this client gives us
function H:Probe()
	if not api() then return DoA:Print("C_DamageMeter: -") end
	local s = current("damage")
	local src = mine(s)
	DoA:Print(("meter %s, sources %s, you %s, amount %s, in combat %s"):format(
		s and "ok" or "-",
		s and (Open(s.combatSources) and #s.combatSources or "hidden") or "-",
		src and "found" or "-",
		src and (DoA.IsSecret(src.totalAmount) and "hidden" or tostring(src.totalAmount)) or "-",
		tostring(InCombatLockdown())))
end

function H:OnEnable()
	DoA:On("PLAYER_REGEN_DISABLED", function() pcall(start) end)
	DoA:On("UNIT_SPELLCAST_SENT", function(_, unit, target, guid) if unit == "player" then pcall(onSent, target, guid) end end)
	DoA:On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, guid, id) if unit == "player" then pcall(onCast, id, nil, guid) end end)
	DoA:On("UNIT_SPELLCAST_INTERRUPTED", function(_, unit, _, id) if unit == "player" then pcall(onInterrupted, id) end end)
	local ok, types = pcall(H.MeterTypes)
	if ok and DoA.char then DoA.char.meterTypes = types end
	DoA:On("UNIT_SPELLCAST_CHANNEL_START", function(_, unit, _, id) if unit == "player" then pcall(onCast, id, true) end end)
	DoA:On("UNIT_SPELLCAST_CHANNEL_STOP", function(_, unit) if unit == "player" then pcall(channelStop) end end)
	-- Blizzard's meter settles a moment after the fight
	DoA:On("PLAYER_REGEN_ENABLED", function()
		C_Timer.After(1.5, function()
			local ok, err = pcall(finish)
			if not ok and DoA.debug then DoA:Print("history: " .. tostring(err)) end
		end)
	end)
end
