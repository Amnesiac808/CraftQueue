-- The recipe route: recipes you haven't learned, put in a sensible order to fetch, and handed to RestedXP as a guide if
-- you have it. Everything but the guide works without RestedXP.
local _, ns = ...
local Data, Queue = ns.Data, ns.Queue
local Route = {}
ns.Route = Route

-- Queue.Mine().route = { { id, name, icon, prof, profName }, ... }, and .guide = { name, text }, the last guide made. The
-- text is kept as it was, so RestedXP finds the same guide after a reload and carries on where you were.
function Route.List()
	local mine = Queue.Mine()
	mine.route = mine.route or {}
	return mine.route
end

local function IndexOf(id)
	for i, e in ipairs(Route.List()) do
		if e.id == id then
			return i
		end
	end
end
function Route.Has(id)
	return IndexOf(id) ~= nil
end

function Route.Remove(id)
	local i = IndexOf(id)
	if i then
		table.remove(Route.List(), i)
		ns.Refresh()
	end
end

-- Takes off what you've learned since, as far as the open profession can tell.
function Route.Tidy()
	local list = Route.List()
	for i = #list, 1, -1 do
		local r = Data.byId[list[i].id]
		if r and r.learned then
			table.remove(list, i)
		end
	end
end

----------------------------------------------------------------------------
-- Where to go for each
----------------------------------------------------------------------------

local function Side()
	return UnitFactionGroup("player") == "Alliance" and "A" or "H"
end
local function Done(quest)
	return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(quest) or false
end

-- How good a way to a recipe each kind is, best first: a person who has it, any trainer, a quest, then what drops it. The
-- auction house comes after everything with a known place, since nobody may be selling it: the guide says to look there
-- before you set off. A quest you've done can't be done again.
local function Rank(src)
	local kind, map = src[1], Data.Spots(src)[1] ~= nil
	if (kind == "T" or kind == "V") and map then
		return 1
	elseif kind == "T" then
		return 2
	elseif kind == "Q" and src[8] and Done(src[8]) then
		return 9
	elseif kind == "Q" and map then
		return 3
	elseif (kind == "M" or kind == "C") and map then
		return 4
	elseif kind == "D" and map then
		return 5
	elseif kind == "A" then
		return 6
	elseif kind == "W" then
		return 8
	end
	return 7
end

-- The places for one recipe that your faction can use. "Any trainer" becomes the trainers there are.
local function Places(id)
	local list = {}
	for _, src in ipairs(Data.From(id).list) do
		if not src[7] or src[7] == Side() then
			local any = src[1] == "T" and not src[3] and ns.Teachers and ns.Teachers[src[8]] or {}
			local found = false
			for _, t in ipairs(any) do
				if not t[5] or t[5] == Side() then
					found = true
					list[#list + 1] = { "T", t[1], t[2], t[3], t[4], nil, t[5] }
				end
			end
			if not found then
				list[#list + 1] = src
			end
		end
	end
	return list
end

-- The best places for one recipe, all equally good, the next best kind of place, and whether it can be traded.
local function Best(id)
	local best, rank, other, otherRank, trade = {}, 99, nil, 99, false
	for _, src in ipairs(Places(id)) do
		trade = trade or src[1] == "A"
		local n = Rank(src)
		if n < rank then
			if best[1] then
				other, otherRank = best[1], rank
			end
			best, rank = { src }, n
		elseif n == rank then
			best[#best + 1] = src
		elseif n < otherRank then
			other, otherRank = src, n
		end
	end
	return best, other, trade
end

function Route.Add(r)
	if not r or r.learned or Route.Has(r.id) then
		return
	elseif not Best(r.id)[1] then
		return Queue.Say("There's no known place to get " .. r.name .. ".")
	end
	local list = Route.List()
	list[#list + 1] = { id = r.id, name = r.name, icon = r.icon, prof = Data.prof, profName = Data.profName }
	Queue.Say(r.name .. " is on your route. Add more if you like.")
	return true
end

-- A quest and what has to be done before it, first to last, without what you've done. seen stops a circle in the data.
local function Chain(id, list, seen)
	list, seen = list or {}, seen or {}
	local q = ns.Quests and ns.Quests[id]
	if q and not seen[id] and not Done(id) then
		seen[id] = true
		if #q[8] == 1 then -- with several, any one of them may be enough: the step names them instead
			Chain(q[8][1], list, seen)
		end
		list[#list + 1] = id
	end
	return list
end

----------------------------------------------------------------------------
-- How to get there
----------------------------------------------------------------------------

-- Boats and zeppelins: { side, what, from, to, only that way }, each end { map, x, y, what it's called }.
local ORG = { 1411, 50.8, 13.8, "the tower outside Orgrimmar", "Orgrimmar" }
local UC = { 1420, 61.4, 59.0, "the tower outside Undercity", "Undercity" }
local GROM = { 1434, 31.1, 29.4, "the tower at Grom'gol", "Grom'gol, Stranglethorn" }
local ISLE = { 2521, 65.8, 83.4, "the dock at Valanaar", "Zephras Isle" }
local BOATS = {
	{ "H", "zeppelin", ORG, UC },
	{ "H", "zeppelin", ORG, GROM },
	{ "H", "zeppelin", UC, GROM },
	{ "H", "skyship", { 1412, 33.4, 22.5, "Skywatcher Plateau", "Mulgore" }, ISLE },
	{ nil, "boat", { 1413, 63.7, 38.6, "the dock in Ratchet", "Ratchet" }, { 1434, 25.9, 73.1, "the dock in Booty Bay", "Booty Bay" } },
	{ nil, "boat", { 1446, 64.9, 21.8, "Steamwheedle Port", "Steamwheedle Port, Tanaris" }, { 2548, 77.0, 52.8, "Powderfuse Port", "Powderfuse Port, Riverglades" } },
	{ "A", "skyship", { 1416, 12.3, 56.3, "the dock in Dalaran", "Dalaran" }, ISLE },
	{ "A", "boat", { 1453, 22.6, 56.1, "Stormwind Harbor", "Stormwind" }, { 1439, 30.7, 41.0, "the dock in Auberdine", "Auberdine" } },
	{ "A", "boat", { 1438, 54.9, 96.2, "the dock in Rut'theran Village", "Rut'theran Village" }, { 1439, 33.2, 40.2, "the dock in Auberdine", "Auberdine" } },
	{ "A", "boat", { 1437, 5.0, 63.5, "the dock in Menethil Harbor", "Menethil Harbor" }, { 1445, 71.6, 56.4, "the dock in Theramore", "Theramore" } },
	{ "A", "boat", { 1439, 32.4, 43.8, "the dock in Auberdine", "Auberdine" }, { 1437, 4.3, 57.2, "the dock in Menethil Harbor", "Menethil Harbor" } },
}
-- What a trip costs, in yards on foot: a boat with the wait, and a flight as a start plus a share of its length.
local BOAT, TAKEOFF, FLYING = 2500, 300, 0.5
local ISLANDS = { [1438] = "Teldrassil", [1457] = "Teldrassil" } -- can't be walked to from the rest of their continent

-- Where a place is in the world: { continent, x, y in yards, the land it's on, map }. Nil if the game can't say.
local function World(map, x, y)
	if type(map) ~= "number" or not C_Map.GetWorldPosFromMapPos then
		return
	end
	local ok, continent, at = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D((x or 50) / 100, (y or 50) / 100))
	if ok and continent and at then
		local wx, wy = at:GetXY()
		return { continent, wx, wy, ISLANDS[map] or continent, map }
	end
end
local function Here()
	local map = C_Map.GetBestMapForUnit("player")
	local ok, at = pcall(C_Map.GetPlayerMapPosition, map or 0, "player")
	if map and ok and at then
		local x, y = at:GetXY()
		return World(map, x * 100, y * 100)
	end
	return map and World(map)
end
local function Yards(a, b)
	return ((a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) ^ 0.5
end

-- On foot. Into another zone there's often a mountain in the way, so that counts for more than the straight line.
local function Walk(a, b)
	return a[5] == b[5] and Yards(a, b) or Yards(a, b) * 1.5 + 300
end

-- The flight points you know: seen on a flight master's map since 2.5.0, or remembered by RestedXP.
local function Knows(id)
	local mine = Queue.Mine().flights
	local theirs = type(RXPCData) == "table" and type(RXPCData.flightPaths) == "table" and RXPCData.flightPaths
	return mine and mine[id] or theirs and theirs[id] and true or false
end
function Route.LearnFlights()
	local map = C_Map.GetBestMapForUnit("player")
	local ok, nodes = pcall(function() return C_TaxiMap.GetAllTaxiNodes(map) end)
	if ok and type(nodes) == "table" then
		local mine = Queue.Mine()
		mine.flights = mine.flights or {}
		for _, node in ipairs(nodes) do
			if node.nodeID and node.state ~= Enum.FlightPathState.Unreachable then
				mine.flights[node.nodeID] = true
			end
		end
	end
end

-- Everywhere you can change from walking to something faster: { at, map, x, y, flight = id, name, who } and the boats' ends.
local function Stations()
	local list = {}
	for id, f in pairs(ns.Flights or {}) do
		local at = (not f[5] or f[5] == Side()) and Knows(id) and World(f[2], f[3], f[4])
		if at then
			list[#list + 1] = { at = at, map = f[2], x = f[3], y = f[4], flight = id, name = f[1], who = f[6] }
		end
	end
	for _, b in ipairs(BOATS) do
		local from, to = World(b[3][1], b[3][2], b[3][3]), World(b[4][1], b[4][2], b[4][3])
		if (not b[1] or b[1] == Side()) and from and to then
			local one = { at = from, map = b[3][1], x = b[3][2], y = b[3][3], name = b[3][4], town = b[3][5], what = b[2] }
			local two = { at = to, map = b[4][1], x = b[4][2], y = b[4][3], name = b[4][4], town = b[4][5], what = b[2] }
			one.boat, two.boat = two, one
			list[#list + 1] = one
			list[#list + 1] = two
		end
	end
	return list
end

-- The quickest way from one place to every station: fills in cost, back (the station before) and by (how you left it).
local function Explore(here, stations)
	for _, s in ipairs(stations) do
		s.done, s.back, s.by = false, nil, nil
		s.cost = here and here[4] == s.at[4] and Walk(here, s.at) or math.huge
	end
	while true do
		local near
		for _, s in ipairs(stations) do
			if not s.done and s.cost < math.huge and (not near or s.cost < near.cost) then
				near = s
			end
		end
		if not near then
			return
		end
		near.done = true
		for _, s in ipairs(stations) do
			if not s.done then
				local cost, by
				if near.boat == s then
					cost, by = BOAT, "boat"
				elseif near.at[1] == s.at[1] then
					local yards = Yards(near.at, s.at)
					if near.at[4] == s.at[4] then
						cost, by = Walk(near.at, s.at), "walk"
					end
					if near.flight and s.flight and (not cost or TAKEOFF + yards * FLYING < cost) then
						cost, by = TAKEOFF + yards * FLYING, "fly"
					end
				end
				if cost and near.cost + cost < s.cost then
					s.cost, s.back, s.by = near.cost + cost, near, by
				end
			end
		end
	end
end
-- What it costs to get to a place after Explore, and the station to walk there from (nil: from where you are).
local function Reach(here, stations, at)
	local least = here and at and here[4] == at[4] and Walk(here, at) or math.huge
	local last
	for _, s in ipairs(stations) do
		if at and s.at[4] == at[4] and s.cost + Walk(s.at, at) < least then
			least, last = s.cost + Walk(s.at, at), s
		end
	end
	return least, last
end
-- The flights and boats on the way to a place: { by, from, to }, in order.
local function Legs(here, stations, at)
	local legs = {}
	if here and at then
		Explore(here, stations)
		local _, s = Reach(here, stations, at)
		while s and s.back do
			if s.by ~= "walk" then
				table.insert(legs, 1, { s.by, s.back, s })
			end
			s = s.back
		end
	end
	return legs
end
local NOT_FOR_ALL = { [62] = true, [63] = true, [84] = true } -- Nighthaven is the druids', Plaguewood Tower whoever holds it
-- The flight point nearest a place, if it's one you're not known to have and it would save a long walk.
local function Unknown(here, at)
	local least, name = 1e9, nil
	for id, f in pairs(ns.Flights or {}) do
		local spot = not NOT_FOR_ALL[id] and (not f[5] or f[5] == Side()) and World(f[2], f[3], f[4])
		if at and spot and spot[1] == at[1] and Yards(spot, at) < least then
			least, name = Yards(spot, at), not Knows(id) and f[1] or nil
		end
	end
	if name and (not here or here[1] ~= at[1] or Yards(here, at) > least + 1500) then
		return name
	end
end

-- The stops in order: { entry, src = where, to = { map, x, y, dungeon }, other = the next best kind of place, trade = true if
-- the auction house may have it }. First what any city or auction house has, then always the quickest to get to, starting
-- from where you are and staying on a continent till it's done. Dungeons come after that, and last what has no place on a map.
function Route.Stops()
	local first, city, open, inside, last = {}, {}, {}, {}, {}
	for _, entry in ipairs(Route.List()) do
		local best, other, trade = Best(entry.id)
		local stop = { entry = entry, src = best[1], other = other, trade = trade, ways = {} }
		for _, src in ipairs(best) do
			local spots = Data.Spots(src)
			local start = src[1] == "Q" and src[8] and ns.Quests and ns.Quests[Chain(src[8])[1]]
			if start and start[3] then
				spots = { { start[3], start[4], start[5] } }
			elseif src[1] == "A" then
				for _, a in ipairs(ns.Auctions or {}) do
					if a[4] == Side() then
						spots[#spots + 1] = { a[1], a[2], a[3] }
					end
				end
			end
			for _, to in ipairs(spots) do
				stop.ways[#stop.ways + 1] = { src = src, to = to, at = World(to[1], to[2], to[3]),
					after = src[1] == "Q" and type(src[3]) == "number" and World(src[3], src[4], src[5]) or nil }
			end
		end
		if stop.src then
			local kind = stop.src[1]
			local to = #stop.ways > 0 and (kind == "A" and city or type(stop.src[3]) == "string" and inside or open) or (kind == "A" or kind == "T") and first or last
			to[#to + 1] = stop
		end
	end
	local here, stations = Here(), nil
	for _, group in ipairs({ city, open, inside }) do
		while #group > 0 do
			stations = stations or Stations()
			Explore(here, stations)
			local pick, way, least
			for i, stop in ipairs(group) do
				for _, w in ipairs(stop.ways) do
					local far = Reach(here, stations, w.at)
					if not w.at or not here then
						far = 2e6
					elseif w.at[1] ~= here[1] then
						far = 1e6 + math.min(far, 5e5)
					end
					if not least or far < least then
						pick, way, least = i, w, far
					end
				end
			end
			local stop = table.remove(group, pick)
			stop.src, stop.to = way.src, way.to
			here = way.after or way.at or here
			first[#first + 1] = stop
		end
	end
	for _, stop in ipairs(last) do
		first[#first + 1] = stop
	end
	return first
end

-- How to get to a stop from the one before, in words, and what a quest needs first: for the list's tooltip.
local function Short(name)
	return (name:gsub(",.*", ""))
end
function Route.Way(stops, stop)
	local lines, here = {}, Here()
	for _, s in ipairs(stops) do
		if s == stop then
			break
		end
		here = s.to and World(s.to[1], s.to[2], s.to[3]) or here
	end
	local at = stop.to and World(stop.to[1], stop.to[2], stop.to[3])
	for _, leg in ipairs(Legs(here, Stations(), at)) do
		lines[#lines + 1] = leg[1] == "fly" and ("Fly from %s to %s"):format(Short(leg[2].name), Short(leg[3].name))
			or ("Take the %s from %s to %s"):format(leg[2].what, Short(leg[2].town), Short(leg[3].town))
	end
	if stop.src[1] == "Q" and stop.src[8] then
		local before = {}
		for _, id in ipairs(Chain(stop.src[8])) do
			if id ~= stop.src[8] then
				before[#before + 1] = ns.Quests[id][1]
			end
		end
		if #before > 0 then
			lines[#lines + 1] = "Do first: " .. table.concat(before, ", ", 1, math.min(#before, 4)) .. (#before > 4 and " and " .. #before - 4 .. " more" or "")
		end
	end
	return lines
end

----------------------------------------------------------------------------
-- RestedXP
----------------------------------------------------------------------------

function Route.HasRestedXP()
	return type(RXPGuides) == "table" and type(RXPGuides.RegisterGuide) == "function"
end

-- Takes out what would mean something in a guide's text.
local function Plain(text)
	return (tostring(text or ""):gsub("[\r\n]+", " "):gsub("<<+", "<"):gsub(">>+", ">"):gsub("%-%-+", "-"))
end
local function MapName(place)
	if type(place) ~= "number" then
		return place
	end
	local info = C_Map.GetMapInfo(place)
	return info and info.name
end

local function Friend(name)
	return "|cRXP_FRIENDLY_" .. Plain(name) .. "|r"
end
local function Enemy(name)
	return "|cRXP_ENEMY_" .. Plain(name) .. "|r"
end

-- Has RestedXP look out for them. Not for "Any enemy", and without the "and 2 more" of a long list.
local function Mob(name)
	return name ~= "Any enemy" and ".mob " .. name:gsub(" and %d+ more$", "") or nil
end

-- A guide being written: its steps, where you'll be by then, and the recipe the steps are for.
local function Step(guide, lines)
	if guide.first then -- what to know before setting off, so also before any flight there
		table.insert(lines, 1, guide.first)
		guide.first = nil
	end
	lines[#lines + 1] = (".train %d,1"):format(guide.entry.id) -- skips the step once you know the recipe
	guide.steps[#guide.steps + 1] = "step\n    " .. table.concat(lines, "\n    ")
end
-- The flights and boats to a place, each a step of its own. Returns the arrow for it, and a word on a flight point you may
-- not have.
local function Go(guide, map, x, y)
	if type(map) ~= "number" or not x then
		return
	end
	local at = World(map, x, y)
	local legs = Legs(guide.here, guide.stations, at)
	for _, leg in ipairs(legs) do
		local from, to = leg[2], leg[3]
		local arrow = (".goto %d,%.1f,%.1f"):format(from.map, from.x, from.y)
		if leg[1] == "fly" then
			Step(guide, { arrow, (".fly %s>>Talk to %s in %s and fly to %s"):format(Short(to.name), from.who and Friend(from.who) or "the flight master", Short(from.name), Plain(to.name)),
				from.who and ".target " .. from.who or nil })
		else
			Step(guide, { arrow, (".zone %d>>Go to %s and take the %s to %s"):format(to.map, from.name, from.what, to.town) })
		end
	end
	local last = legs[#legs]
	local new = Unknown(last and last[3].at or guide.here, at)
	guide.here = at or guide.here
	return (".goto %d,%.1f,%.1f"):format(map, x, y), new and (">>The nearest flight point is %s. Fly there if you have it"):format(Plain(new)) or nil
end
local function Put(lines, ...)
	for i = 1, select("#", ...) do
		local line = select(i, ...)
		if line then
			lines[#lines + 1] = line
		end
	end
	return lines
end

local function WayIn(door)
	return (">>The arrow takes you to the way into %s"):format(Plain(door[4]:gsub(" %(.*", "")))
end

-- A quest in up to three steps: take it, do it, hand it in. RestedXP shows what's left to do from the game's own quest log.
-- door: the way into the dungeon its giver is in, { map, x, y, dungeon }.
local function QuestSteps(guide, id, nextGiver, note, door)
	local q = ns.Quests[id]
	local name, giver, map, x, y, level, before, goals = q[1], q[2], q[3], q[4], q[5], q[7], q[8], q[9]
	if map then
		door = nil
	elseif door then
		map, x, y = door[1], door[2], door[3]
	end
	name = "|cRXP_PICK_" .. Plain(name) .. "|r"
	local need = {}
	if level then
		need[1] = "needs level " .. level
	end
	need[#need + 1] = note
	local arrow, new = Go(guide, map, x, y)
	local lines = Put({}, arrow, (".accept %d>>Take the quest %s%s%s%s"):format(id, name, giver and " from " .. Friend(giver) or "", map and " in " .. Plain(door and door[4] or MapName(map)) or "",
		#need > 0 and " (" .. table.concat(need, ", ") .. ")" or ""), door and WayIn(door) or nil, new)
	if #before > 1 then
		local names = {}
		for _, b in ipairs(before) do
			if ns.Quests[b] and not Done(b) then
				names[#names + 1] = Plain(ns.Quests[b][1])
			end
		end
		if #names > 0 then
			lines[#lines + 1] = ">>If it isn't offered, do one of these first: " .. table.concat(names, ", ")
		end
	end
	Step(guide, Put(lines, giver and ".target " .. Plain(giver)))
	if #goals > 0 then
		lines = {}
		local arrows, enemies = {}, {}
		for _, g in ipairs(goals) do
			local to, near = nil, nil
			if g[2] and not arrows[g[2] .. "," .. g[3] .. "," .. g[4]] then
				arrows[g[2] .. "," .. g[3] .. "," .. g[4]] = true
				to, near = Go(guide, g[2], g[3], g[4])
			end
			Put(lines, to, near, (".complete %d,%d"):format(id, g[1]), g[6] and g[5] and ">>From " .. Enemy(g[5]) or nil)
			if g[5] and not enemies[g[5]] then
				enemies[g[5]] = true
				lines[#lines + 1] = Mob(Plain(g[5]))
			end
		end
		Step(guide, lines)
	end
	-- Quests new to Forever have nobody listed to take them, unless whoever has the next one does.
	local to = q[10] or nextGiver and { nextGiver[2], nextGiver[3], nextGiver[4], nextGiver[5] }
	local who, where = to and to[1], to and MapName(to[2])
	arrow, new = nil, nil
	if to then
		arrow, new = Go(guide, to[2], to[3], to[4])
	end
	Step(guide, Put({}, arrow, (".turnin %d>>Hand in %s%s"):format(id, name, who and " to " .. Friend(who) .. (where and " in " .. Plain(where) or "")
		or ". I don't know who takes it: your quest log says"), new, who and ".target " .. Plain(who)))
end

-- One stop. RestedXP ticks a recipe item off once it's in your bags and a trainer's recipe once you know it.
local function StopSteps(guide, stop)
	local entry, src = stop.entry, stop.src
	local kind, who, place, note = src[1], src[2], MapName(src[3]), src[6]
	local from = Data.From(entry.id)
	guide.entry = entry
	local more = {}
	if note then
		more[#more + 1] = Plain(note)
	end
	if from.skill > 0 then
		more[#more + 1] = "needs skill " .. from.skill
	end
	local chain = kind == "Q" and src[8] and Chain(src[8]) or {}
	if stop.trade and kind ~= "A" and kind ~= "T" then
		local price, at = nil, nil
		if from.item and ns.Money then
			price, at = ns.Money.Each(from.item)
		end
		guide.first = (">>|cRXP_LOOT_%s|r: check the auction house before you set off. It can be traded, so you may not need the %s%s"):format(
			Plain(entry.name), #chain > 0 and "quest" or "trip", at == "ah" and " (about " .. Plain(ns.Money.Text(price)) .. ")" or "")
	end
	if #chain > 0 then
		for i, id in ipairs(chain) do
			local after = ns.Quests[chain[i + 1]]
			QuestSteps(guide, id, after and after[3] and after, i == #chain and ("gives %s%s"):format(Plain(entry.name), #more > 0 and ", " .. table.concat(more, ", ") or "") or nil,
				i == #chain and Data.Spots(src)[1] or nil)
		end
		return
	end
	local at = place and " in " .. Plain(place) or ""
	local name = who and Plain(who)
	local say, tag
	if kind == "T" then
		say = name and ("Talk to %s%s"):format(Friend(name), at)
			or ("Go to any %s trainer. A city guard can show you one"):format(Plain(entry.profName))
		tag = name and ".target " .. name
	elseif kind == "V" and name then
		say, tag = ("Buy it from %s%s"):format(Friend(name), at), place and ".target " .. name or nil
	elseif kind == "Q" then
		local quest, giver = (name or ""):match("^(.*) %((.-)%)$")
		say = (src[8] and Done(src[8]) and "You've done its quest, |cRXP_PICK_%s|r%s%s. It can't be done again"
			or "Do the quest |cRXP_PICK_%s|r%s%s"):format(quest or name or "", giver and ", from " .. giver or "", at)
		tag = giver and ".target " .. giver
	elseif kind == "A" then
		say = "Look for it at the auction house"
	elseif kind == "M" and name then
		say = ("Kill %s%s"):format(Enemy(name), at)
		tag = Mob(name)
	elseif kind == "D" then
		say = Plain(place or "A dungeon") .. (name and ": " .. Enemy(name) or "")
	elseif kind == "W" then
		say = "A rare drop from enemies around the world"
	else
		say = (name or "Get it") .. at
	end
	local arrow, new
	if stop.to then
		arrow, new = Go(guide, stop.to[1], stop.to[2], stop.to[3])
	end
	local inside = arrow and stop.to[4] and WayIn(stop.to) or nil
	local lines = Put({}, arrow, ">>|cRXP_LOOT_" .. Plain(entry.name) .. "|r: " .. say .. (#more > 0 and " (" .. table.concat(more, ", ") .. ")" or ""), inside, new)
	local other = stop.other
	if other and kind == "A" and (other[1] == "M" or other[1] == "D") then
		local where = MapName(other[3])
		lines[#lines + 1] = (">>Or get it from %s%s"):format(Enemy(other[2] or "enemies"), where and " in " .. Plain(where) or "")
	end
	if kind == "T" or not from.item then
		lines[#lines + 1] = (".train %d>>Learn %s"):format(entry.id, Plain(entry.name))
	else
		lines[#lines + 1] = (".collect %d,1"):format(from.item)
	end
	Step(guide, Put(lines, tag))
end

function Route.Text(name)
	local guide = { steps = {}, here = Here(), stations = Stations() }
	for _, stop in ipairs(Route.Stops()) do
		StopSteps(guide, stop)
	end
	return "#forever\n#group CraftQueue\n#name " .. name .. "\n" .. table.concat(guide.steps, "\n") .. "\n"
end

local function Hand(guide)
	local ok, taken = pcall(RXPGuides.RegisterGuide, guide.text)
	return ok and taken ~= false
end

-- RestedXP's own functions, which can take a guide out again and show one. They aren't meant for other addons, so nothing
-- here counts on them being there.
local function Inside()
	local ok, rxp = pcall(function() return LibStub("AceAddon-3.0"):GetAddon("RXPGuides", true) end)
	return ok and type(rxp) == "table" and type(rxp.guides) == "table" and type(rxp.guideList) == "table" and rxp or nil
end
local function Ours(guide)
	return type(guide) == "table" and type(guide.group) == "string" and guide.group:gsub("^[%*%+]", "") == "CraftQueue"
end
-- Takes CraftQueue's guides out of RestedXP's menu, all but the one named. Its own RemoveGuide looks them up by number,
-- while they're kept by name (4.11.46), so it never finds one. Returns false if that went wrong.
local function TakeOut(rxp, but)
	return (pcall(function()
		if Ours(rxp.currentGuide) and rxp.currentGuide.name ~= but then
			rxp:LoadGuide(rxp.emptyGuide)
		end
		for _, list in pairs(rxp.guideList) do
			local names = list.names_ or {}
			for i = #names, 1, -1 do
				local one = names[i]
				if Ours(one) and one.name ~= but then
					table.remove(names, i)
					if list[one.name] then
						rxp.guides[list[one.name]] = nil
						list[one.name] = nil
					end
				end
			end
		end
	end))
end

-- Is there a guide of ours in RestedXP?
function Route.Sent()
	return Route.HasRestedXP() and Queue.Mine().guide ~= nil
end

function Route.Unsend()
	if InCombatLockdown() then
		return Queue.Say("Not in combat. Try again after the fight.")
	end
	local rxp = Inside()
	Queue.Mine().guide = nil -- or it would be back at the next login
	local gone = rxp and TakeOut(rxp)
	Queue.Say(gone and "Your route is out of RestedXP. It's still here if you want it again." or "Your route will be out of RestedXP after a /reload.")
end

function Route.Clear()
	local list = Route.List()
	for i = #list, 1, -1 do
		list[i] = nil
	end
	ns.Refresh()
end

-- A new name each time, or RestedXP would start a changed route in the middle. The one before it goes.
function Route.Send()
	if not Route.HasRestedXP() then
		return Queue.Say("That needs the RestedXP Guides addon.")
	elseif #Route.List() == 0 then
		return Queue.Say("There's nothing on your route.")
	elseif InCombatLockdown() then
		return Queue.Say("Not in combat. Try again after the fight.")
	end
	local mine = Queue.Mine()
	local name = "Recipes " .. date("%d %b %H:%M:%S")
	local guide = { name = name, text = Route.Text(name) }
	if not Hand(guide) then
		return Queue.Say("RestedXP didn't take the route.")
	end
	mine.guide = guide
	local rxp, shown = Inside(), false
	if rxp then
		local now = rxp.currentGuide
		local free = not now or now.empty or Ours(now) -- any other guide you're following stays
		TakeOut(rxp, name)
		if free and rxp.LoadGuideTable then
			pcall(rxp.LoadGuideTable, rxp, "CraftQueue", name)
			shown = type(rxp.currentGuide) == "table" and rxp.currentGuide.name == name
		end
	end
	Queue.Say(shown and "RestedXP is showing your route." or ('RestedXP has it. Click the cog on its window, then CraftQueue, then "%s".'):format(name))
end

-- At login, before RestedXP looks for the guide you were on.
function Route.Start()
	local guide = Queue.Mine().guide
	if guide and guide.text and Route.HasRestedXP() then
		Hand(guide)
	end
end
