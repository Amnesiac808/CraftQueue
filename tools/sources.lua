-- Builds Sources.lua (where to get each recipe) from AllTheThings' WoW Forever data (MIT).
-- lua tools/sources.lua <AllTheThings checkout>/.contrib/.db/forever <list of files> <pfQuest checkout> > Sources.lua
-- pfQuest (MIT) says who takes each quest and where enemies are. It's from the original game: quests new to Forever aren't in it.
-- Its files are Lua: each is run with stand-in functions, and the tree they build is walked.
local root, listFile, pfQuest = arg[1], arg[2], arg[3]
local names = {} -- names[kind][id], from the comments: n(123, {	-- Name <Title>
local function Name(kind, id, text)
	names[kind] = names[kind] or {}
	text = text:gsub(" / .*$", ""):gsub("%s*%b[]", ""):gsub("%s*%b<>", ""):gsub("%s*%(RECIPE!%)", ""):gsub("%s*%(removed%)", "")
		:gsub("%s*%(%d+/%d+%)", ""):gsub("%s*%(%a[%a ]*, %d+%-?%d*, [^)]+%)", ""):gsub("%s*%([AH]%)$", ""):gsub("%s*%(Alliance%)$", ""):gsub("%s*%(Horde%)$", ""):gsub("%s+$", "")
	if text ~= "" and not names[kind][id] then names[kind][id] = text end
end
local WHO = { cr = true, crs = true, qg = true, qgs = true } -- lists of creatures, not of quests or items
local files = {}
for path in io.lines(listFile) do files[#files + 1] = path end
local text = {}
for _, path in ipairs(files) do
	local f = assert(io.open(path)); text[path] = f:read("a"); f:close()
	local key
	for line in text[path]:gmatch("[^\n]+") do
		local fn, id, comment = line:match("(%a+)%((%d+)[,)].-%-%-%s*(.+)$")
		if fn then Name(fn, tonumber(id), comment) end
		key = line:match("%f[%w](%a+) = {[^}]*$") or not line:find("}", 1, true) and key or nil
		id, comment = line:match("^%s*(%d+),%s*%-%-%s*(.+)$")
		if id and WHO[key] then Name("list", tonumber(id), comment) end
		id, comment = line:match("minReputation = { (%d+), [%u_%d]+ },%s*%-%-%s*([^,]+),")
		if id then Name("faction", tonumber(id), comment) end
		local one
		one, id, comment = line:match("%f[%w](%a+) = {?%s*(%d+)%s*}?,%s*%-%-%s*(.+)$")
		if id and WHO[one] then Name("list", tonumber(id), comment) end
		id, comment = line:match('provider = { "n", (%d+) },%s*%-%-%s*(.+)$')
		if id then Name("list", tonumber(id), comment) end
		id, comment = line:match("%(([%u_]+), {%s*%-%-%s*(.+)$")
		if id then Name("const", id, comment) end
	end
end

-- Stand-ins: an unknown CAPITAL name is a constant, any other an ordinary function.
local const = {}
const.__index = function(t, k) return setmetatable({ const = (rawget(t, "const") or "?") .. "." .. tostring(k) }, const) end
const.__concat = function(a, b) return tostring(a) .. tostring(b) end
const.__tostring = function(t) return rawget(t, "const") end
const.__call = function(t) return t end
for _, op in ipairs({ "add", "sub", "mul", "div", "unm" }) do const["__" .. op] = function(a, b) return type(a) == "number" and a or b end end
local MAPS, roots = {}, {} -- name -> map, and map -> true for the maps the game has
for line in text[root .. "/.config/constants/maps.lua"]:gmatch("[^\n]+") do
	local k, id = line:match("^%s*([%u%d_]+)%s*=%s*(%d+)[;,]")
	if k then MAPS[k] = tonumber(id) end
end
local wago = root .. "/.config/.wago/"
local function Csv(name)
	local f = assert(io.popen('ls "' .. wago .. '"' .. name .. ".[0-9]*.csv")); local path = f:read("l"); f:close()
	local head, rows = nil, {}
	for line in io.lines(path) do
		local row, n, at = {}, 0, 1
		while at <= #line + 1 do
			local quoted, after = line:match('^"([^"]*)",?()', at)
			local plain, next_ = line:match("^([^,]*),?()", at)
			n = n + 1
			row[head and head[n] or n] = quoted or plain
			at = math.max(quoted and after or next_, at + 1)
		end
		if head then rows[#rows + 1] = row else head = row end
	end
	return rows
end
local mapOf = {} -- area -> map
for _, row in ipairs(Csv("UiMapAssignment")) do
	MAPS[tonumber(row.UiMapID)] = true
	if tonumber(row.AreaID) > 0 and row.UiMapID ~= "1453" then -- Stormwind's map covers more than it did
		mapOf[tonumber(row.AreaID)] = tonumber(row.UiMapID)
	end
end
pfDB = setmetatable({}, { __index = function(t, k) t[k] = {}; return t[k] end })
for _, name in ipairs({ "quests", "units", "objects", "enUS/units", "enUS/objects" }) do dofile(pfQuest .. "/db/" .. name .. ".lua") end
-- Where most of a creature's or a thing's spots are together: map, x, y. In the map asked for, if it's there at all.
local function Crowd(kind, id, map)
	local all = (pfDB[kind].data[id] or {}).coords or {}
	local spots, there = {}, {}
	for _, at in pairs(all) do
		local m = mapOf[at[3]]
		if m then
			spots[#spots + 1] = { m, at[1], at[2] }
			if m == map then there[#there + 1] = spots[#spots] end
		end
	end
	if #there > 0 then spots = there end
	table.sort(spots, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] elseif a[2] ~= b[2] then return a[2] < b[2] end return a[3] < b[3] end)
	local best, most
	for _, a in ipairs(spots) do
		local n = 0
		for _, b in ipairs(spots) do
			if a[1] == b[1] and (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2 < 36 then n = n + 1 end
		end
		if not most or n > most then best, most = a, n end
	end
	return best
end
local standing = {} -- creature -> the places AllTheThings has for it, newer than pfQuest's
local function Stood(id, at)
	if id and at and type(at[3]) == "number" and MAPS[at[3]] then
		standing[id] = standing[id] or {}
		table.insert(standing[id], { at[3], at[1], at[2] })
	end
end
local function Stands(id, map)
	for _, at in ipairs(standing[id] or {}) do if at[1] == map then return at end end
	return not map and standing[id] and standing[id][1] or nil
end
local recipeItems, trainer, quest, prof = {}, {}, {}, nil -- item -> spell
local function Node(fn) return function(...)
	local a = { ... }
	local node = { fn = fn }
	for i = 1, select("#", ...) do
		local v = a[i]
		if type(v) == "table" and not rawget(v, "const") then
			if node.t and rawget(node.t, "fn") == "createHeader" then node.id = node.t end -- n(A_HEADING, { ... })
			node.t = v
		elseif node.id == nil then node.id = v
		else node.id2 = v end
	end
	return setmetatable(node, { __concat = function() return "" end })
end end
local env = setmetatable({}, { __index = function(_, k)
	if _G[k] and type(k) == "string" and k:lower() == k then return _G[k] end
	if k:match("^%u") then return setmetatable({ const = k }, const) end
	return Node(k)
end })
env.MAP = setmetatable({}, { __index = function(_, k) return MAPS[k] or tostring(k) end })
env.root = function(where, t) roots[#roots + 1] = { fn = "root", id = where, t = type(t) == "table" and t or {}, file = env.file } return t end
env.print = function() end
for _, k in ipairs({ "maproot", "instanceroot", "profession" }) do
	env[k] = function(...) local n = Node(k)(...); n.file = env.file; roots[#roots + 1] = n; return n end
end
env.SymSelector = setmetatable({ select = function(name) return { sel = name } end }, { __index = function(_, k) return k end })
local bad = 0
for _, path in ipairs(files) do
	env.file = path
	local profession = path:match("/profession db/(.-)%.lua$")
	if profession then
		local section
		for line in text[path]:gmatch("[^\n]+") do
			section = line:match("^%-%-%- (%u+) %-%-%-") or section
			local item, spell = line:match("^i%((%d+), (%d+)%)")
			if item then
				item, spell = tonumber(item), tonumber(spell)
				if item > 0 then recipeItems[item] = spell
				elseif section == "QUEST" then quest[spell] = true
				else trainer[spell] = true end
			end
		end
	elseif not path:find("/%.config/") then
		local chunk, err = load(text[path], "@" .. path, "t", env)
		local ok, why = false, err
		if chunk then ok, why = pcall(chunk) end
		if not ok then bad = bad + 1; io.stderr:write("skipped ", path:match("[^/]+$"), ": ", tostring(why):sub(1, 140), "\n") end
	end
end
-- What any trainer of the profession teaches: the recipes under its four ranks. The rest have their own teacher.
local general = {}
local special = {} -- recipe -> the group only a few trainers teach
for _, path in ipairs(files) do
	if path:find("/professions/") then
		local rank, group
		for line in text[path]:gmatch("[^\n]+") do
			local sel = line:match("symselector = SymSelector%.([%u_]+)")
			if sel then
				rank = sel:find("_APPRENTICE$") or sel:find("_JOURNEYMAN$") or sel:find("_EXPERT$") or sel:find("_ARTISAN$")
				group = sel
			end
			local id = line:match("%f[%w]r%((%d+)")
			if id and rank then general[tonumber(id)] = group
			elseif id and group then special[tonumber(id)] = group end
		end
	end
end
-- The trainers of those groups
local teachers = {}
for _, path in ipairs(files) do
	if text[path]:find("SymSelector.select(", 1, true) then
		local npc
		local inside = text[path]:match("\ninstanceroot%(%d+, {%s*%-%-%s*([^\n]+)") -- trainers in a dungeon have no other place
		for line in text[path]:gmatch("[^\n]+") do
			local id, name = line:match("%f[%w]n%((%d+), {%s*%-%-%s*(.+)$")
			if id then npc = { id = tonumber(id), who = (name:gsub("%s*<.->.*", "")), map = inside } end
			if line:find("%f[%w]q%(%d") then npc = nil end -- a quest's place isn't a trainer's
			if npc then
				if line:find("coord = {", 1, true) and npc.x then npc = { who = "?" } end -- someone the line above didn't name
				local x, y, map = line:match("coord = { ([%d.]+), ([%d.]+), MAP%.([%u_]+)")
				if x then npc.x, npc.y, npc.map = tonumber(x), tonumber(y), map end
				if line:find("ALLIANCE_ONLY") then npc.side = "A" elseif line:find("HORDE_ONLY") then npc.side = "H" end
				local sel = line:match('SymSelector%.select%("([%u_]+)"%)')
				if sel then
					teachers[sel] = teachers[sel] or {}
					table.insert(teachers[sel], npc)
				end
			end
		end
	end
end
local skills = {}
for id, n in text[root .. "/.config/exports/Skill Level Requirements.lua"]:gmatch("%[(%d+)%] = (%d+)") do skills[tonumber(id)] = tonumber(n) end

----------------------------------------------------------------------------
-- Walk the tree
----------------------------------------------------------------------------
local function Is(v, name) return type(v) == "table" and rawget(v, "const") == name end
local function Pretty(c) -- FACTION_ARGENT_DAWN -> Argent Dawn
	local key = type(c) == "table" and rawget(c, "const") or c
	if type(key) == "number" then -- a reputation amount, or a faction's number
		return key >= 42000 and "Exalted" or key >= 21000 and "Revered" or key >= 9000 and "Honored" or key >= 3000 and "Friendly" or "Neutral"
	end
	if names.const and names.const[key] then return names.const[key] end
	key = key:gsub("^FACTION_FOREVER_", ""):gsub("^FACTION_", ""):gsub("^EVENTS%.", ""):gsub("_", " "):lower()
	return (key:gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end):gsub(" Of ", " of "):gsub(" The ", " the "))
end
local function NpcName(id)
	local n = names.n and names.n[id] or names.list and names.list[id]
	return n and n:gsub("%s*<.->", "") or nil
end
local STANDING = { "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local asks = {} -- NPC id -> the sides it has quests for
local instanceOf = {} -- NPC id -> the dungeon it's in
local sources = {} -- spell -> list
local function Add(spell, src)
	local list = sources[spell] or {}
	sources[spell] = list
	for _, o in ipairs(list) do
		if o.kind == src.kind and o.who == src.who and o.place == src.place then
			if o.side ~= src.side then o.side = nil end
			return
		end
	end
	list[#list + 1] = src
end
local function Coord(t)
	local c = t and rawget(t, "coord") or t and rawget(t, "coords") and t.coords[1]
	if type(c) == "number" then c = t.coords end -- one place, written as if it were a list
	if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" then return c end
end
local function Creatures(t)
	local ids = {}
	for _, key in ipairs({ "crs", "cr", "qg", "qgs", "provider" }) do
		local v = t and rawget(t, key)
		if type(v) == "number" then ids[#ids + 1] = v
		elseif type(v) == "table" and not rawget(v, "const") then
			if v[1] == "n" then ids[#ids + 1] = v[2]
			elseif type(v[1]) == "number" then for _, id in ipairs(v) do ids[#ids + 1] = id end end
		end
	end
	return ids
end
local stock, quests, entrances, flights = {}, {}, {}, {} -- what a group of goods holds; quests; dungeon doors; flight masters
local function List(ids, most)
	local out, seen = {}, {}
	for _, id in ipairs(ids) do
		local n = type(id) == "string" and id or NpcName(id)
		if n and not seen[n] then seen[n] = true; out[#out + 1] = n end
	end
	local extra = #out - most
	if extra > 0 then return table.concat(out, ", ", 1, most) .. " and " .. extra .. " more" end
	return #out > 0 and table.concat(out, ", ") or nil
end
local function Side(races)
	return Is(races, "ALLIANCE_ONLY") and "A" or Is(races, "HORDE_ONLY") and "H" or nil
end

-- Picked up off a dungeon's floor. The recipe is learned by clicking it, so there's nothing to buy or sell, though the
-- game's data has an item for it.
local found = 0
local FLOOR = { [22704] = "Click the schematic on the floor next to Golem Lord Argelmach" }
-- A dungeon with more than one way in: its part's heading -> what to call it
local DOORS = {
	["Dire Maul"] = { ["Warpwood Quarter"] = "east wing", ["Gordok Commons"] = "north wing", ["Capital Gardens"] = "west wing" },
	["Stratholme"] = { ["Main Gate"] = "main gate", ["Service Entrance"] = "service entrance" },
}
local Walk
local function Place(item, own, c, spell)
	local src = { side = Side(own and rawget(own, "races")) or c.side, place = c.door or c.instance or c.zone, notes = {} }
	local coord = Coord(own) or c.coord
	if coord then src.x, src.y = coord[1], coord[2]; if type(coord[3]) == "number" and (not c.instance or MAPS[coord[3]]) then src.place = coord[3] elseif c.instance then src.x, src.y = nil, nil end end
	local crs = Creatures(own)
	local desc = own and rawget(own, "description")
	local thing = own and type(rawget(own, "provider")) == "table" and own.provider[1] == "o" and own.provider[2]
	if c.quest then
		src.kind, src.who, src.more = "Q", c.quest, c.questId
	elseif c.vendor and c.npc then
		src.kind, src.who = "V", c.npc
	elseif c.common then
		src.kind, src.who = "V", c.event and "Holiday vendors" or "Most profession supply vendors"
		src.place = nil
	elseif c.world then
		src.kind, src.place = "W", nil
		local where, seen, names_ = {}, {}, nil
		for _, id in ipairs(crs) do
			local d = instanceOf[id]
			if d and not seen[d] then seen[d] = true; where[#where + 1] = d end
		end
		if #where > 0 then
			src.kind, src.who, src.place = "D", "Bosses", List(where, 5)
		elseif #crs > 0 then src.kind, src.who = "M", List(crs, 3)
		elseif own and rawget(own, "maps") then src.maps = own.maps end
	elseif c.instance then
		src.kind = "D"
		src.who = List(crs, 3) or c.npc or (c.object and c.object) or not thing and "Any enemy" or nil
		src.x, src.y = nil, nil
		if FLOOR[spell] then
			src.notes[1], desc = FLOOR[spell], nil
		elseif thing and type(desc) ~= "string" or thing and #desc >= 90 then
			src.notes[1] = "It lies in one of a few spots inside"
		end
	elseif c.drops or c.rare then
		src.kind = "M"
		src.who = List(crs, 3) or c.npc or "Any enemy"
	elseif c.object then
		src.kind, src.who = "C", c.object
	elseif c.quests then
		src.kind, src.who = "Q", List(crs, 2) or c.container or "Quest reward"
	elseif c.npc then
		src.kind, src.who = "V", c.npc
	else
		src.kind, src.who = "C", c.container or List(crs, 2) or "Special reward"
	end
	if own and rawget(own, "isLimited") then src.notes[#src.notes + 1] = "limited stock" end
	local rep = own and rawget(own, "minReputation")
	if type(rep) == "table" and rep[1] then
		src.notes[#src.notes + 1] = (Pretty(rep[2] or "NEUTRAL")) .. " with " .. (names.faction and names.faction[rep[1]] or Pretty(rep[1]))
	elseif c.rep and c.rep[2] > 1 then
		src.notes[#src.notes + 1] = (STANDING[c.rep[2]] or "?") .. " with " .. Pretty(c.rep[1])
	end
	if c.event then src.notes[#src.notes + 1] = "during " .. c.event end
	if type(desc) == "string" and #desc < 90 then src.notes[#src.notes + 1] = (desc:gsub("%.$", "")) end
	if src.kind == "C" and c.from then -- a parcel you get for a quest: where that quest is
		local first
		for _, id in ipairs(c.from) do
			local q = quests[id]
			if q and q.at and MAPS[q.at[3]] and (not first or id < first) then first = id end
		end
		if first then
			local q = quests[first]
			src.place, src.x, src.y, src.side = q.at[3], q.at[1], q.at[2], q.side
			src.notes[#src.notes + 1] = ("comes for the quest %s%s"):format(q.name, q.giver and " from " .. q.giver or "")
		end
	end
	-- Where AllTheThings only knows the zone: where most of them are, from pfQuest
	if not src.x and src.kind ~= "D" and src.kind ~= "W" and not c.quest and (src.place == nil or MAPS[src.place]) and (#crs == 0 or #crs <= 3 or src.place) then
		local ids_, best = { table.unpack(crs) }, nil
		if #ids_ == 0 and c.npcId then ids_[1] = c.npcId end
		for _, id in ipairs(ids_) do
			local spot = Stands(id, src.place) or Crowd("units", id, src.place)
			if spot and (not src.place or spot[1] == src.place) then best = spot break end
		end
		if best then src.place, src.x, src.y = best[1], best[2], best[3]; found = found + 1 end
	end
	Add(spell, src)
end

local function With(c, more)
	local n = setmetatable({}, { __index = c })
	for k, v in pairs(more) do n[k] = v end
	return n
end
local function Children(t, c)
	if rawget(t, "fn") then return Walk(t, c) end
	for k, v in ipairs(t) do
		if type(v) == "table" and not rawget(v, "const") then Walk(v, c) end
	end
	for _, k in ipairs({ "groups", "g" }) do
		local v = rawget(t, k)
		if type(v) == "table" then Walk(v, c) end
	end
end
-- The way into one part of a dungeon. The first is also the way in when it isn't known which part.
local function Door(dungeon, name, t)
	local at = Coord(t)
	if at and MAPS[at[3]] then
		entrances[name] = { at[3], at[1], at[2] }
		entrances[dungeon] = entrances[dungeon] or entrances[name]
	end
end
function Walk(node, c)
	if type(node) ~= "table" or rawget(node, "const") then return end
	local fn, id, t = rawget(node, "fn"), rawget(node, "id"), rawget(node, "t")
	if not fn then
		local both = false
		for key, side in pairs({ allianceQuestData = "A", hordeQuestData = "H" }) do -- one entry for each side's own quest
			local q = rawget(node, key)
			if type(q) == "table" and rawget(q, "fn") == "q" and type(q.t) == "table" then
				both = true
				local own = {}
				for k, v in pairs(node) do if k ~= "allianceQuestData" and k ~= "hordeQuestData" then own[k] = v end end
				for k, v in pairs(q.t) do own[k] = v end
				Walk({ fn = "q", id = q.id, t = own }, With(c, { side = side }))
			end
		end
		return both or Children(node, c)
	end
	local more = {}
	if t and not rawget(t, "fn") then
		if Side(rawget(t, "races")) then more.side = Side(t.races) end
		if Coord(t) then more.coord = Coord(t) end
	end
	if fn == "maproot" then more.zone = type(rawget(node, "id2")) == "number" and node.id2 or id
	elseif fn == "instanceroot" or fn == "inst" then
		more.instance = names[fn] and names[fn][id] or "a dungeon"
		more.coord = false -- the door, which isn't where the things inside are
		for _, at in ipairs({ t and rawget(t, "coord") or false, table.unpack(t and rawget(t, "coords") or {}) }) do
			if at and type(at) == "table" and MAPS[at[3]] and not entrances[more.instance] then entrances[more.instance] = { at[3], at[1], at[2] } end
		end
	elseif fn == "fp" and t and Coord(t) then
		local at = Coord(t)
		flights[id] = { at[3], at[1], at[2], NpcName(t.cr or 0), Side(rawget(t, "races")) or c.side }
	elseif fn == "m" and not c.instance and type(id) == "number" then more.zone = id
	elseif fn == "applyevent" then more.event = Pretty(id)
	elseif fn == "root" and Is(id, "ROOTS.WorldDrops") then more.world = true
	elseif fn == "q" then
		more.quest, more.questId = names.q and names.q[id] or "A quest", id
		local giver = List(Creatures(t), 1)
		if t and not rawget(t, "fn") and c.pass == 1 and #Creatures(t) == 1 then Stood(Creatures(t)[1], Coord(t)) end
		if t and not rawget(t, "fn") then quests[id] = { name = more.quest, giver = giver, at = Coord(t), side = more.side or c.side, t = t } end
		for _, npc in ipairs(t and not rawget(t, "fn") and Creatures(t) or {}) do
			asks[npc] = asks[npc] or {}
			asks[npc][more.side or c.side or "both"] = true
		end
		if giver then more.quest = more.quest .. " (" .. giver .. ")" end
	elseif fn == "o" then more.object = names.o and names.o[id] or "A chest"
	elseif fn == "e" then more.npc = names.e and names.e[id]
		if c.instance and t then for _, npc in ipairs(Creatures(t)) do instanceOf[npc] = c.instance end end
	elseif fn == "n" and type(id) == "number" then
		more.npc, more.npcId = NpcName(id) or "Someone", id
		local at = c.pass == 1 and not c.instance and t and not rawget(t, "fn") and Coord(t)
		if at then Stood(id, at) end
		if c.instance then instanceOf[id] = c.instance end
	elseif fn == "n" and type(id) == "table" then
		local k = rawget(id, "const")
		if k == "VENDORS" then more.vendor = true
		elseif k == "COMMON_VENDOR_ITEMS" then more.common = true
		elseif k == "ZONE_DROPS" then more.drops = true
		elseif k == "RARES" then more.rare = true
		elseif k == "QUESTS" then more.quests = true end
	elseif fn == "i" and type(id) == "number" then
		local own = t and not rawget(t, "fn") and t or nil
		if recipeItems[id] and c.pass == 2 then Place(id, own, c, recipeItems[id]) end
		more = { container = names.i and names.i[id], from = own and (own.sourceQuests or { own.sourceQuest }) }
	elseif (fn == "r" or fn == "recipe") and type(id) == "number" and c.pass == 2 and (c.zone or c.instance) then
		if not general[id] and (c.quest or c.npc or c.instance) then Place(nil, t, c, id) end
	elseif fn == "bubbleDownClassicRep" and t then
		for i, part in ipairs(t) do Walk(part, With(c, { rep = { id, i } })) end
		return
	end
	local head = fn == "n" and id or fn == "m" and t and rawget(t, "headerID")
	head = type(head) == "table" and rawget(head, "fn") and type(rawget(head, "t")) == "table" and rawget(head.t, "readable")
	local door = head and c.instance and DOORS[c.instance] and DOORS[c.instance][head]
	if door then more.door = c.instance .. " (" .. door .. ")"; Door(c.instance, more.door, t); more.coord = false end
	if t and type(rawget(t, "symselector")) == "string" then stock[t.symselector] = t end
	if fn == "n" and more.npc and t and c.pass == 2 and type(rawget(t, "sym")) == "table" and (c.vendor or not c.drops) then
		local here = With(c, more)
		here.vendor = true
		local function Sells(item, own) if recipeItems[item] then Place(item, own, here, recipeItems[item]) end end
		for _, op in ipairs(t.sym) do
			local group = op.sel and stock[op.sel]
			for _, i in ipairs(group and rawget(group, "groups") or {}) do
				if rawget(i, "fn") == "i" then Sells(i.id, i.t) end
			end
			if op[1] == "select" and op[2] == "itemID" then
				for k = 3, #op do Sells(op[k]) end
			end
		end
	end
	if t then Walk(t, next(more) and With(c, more) or c) end
end
for pass = 1, 2 do for _, r in ipairs(roots) do Walk(r, { pass = pass }) end end
-- A trainer who only has quests for one side is taken to be that side's
for _, group in pairs(teachers) do
	for _, t in ipairs(group) do
		local sides = not t.side and t.id and asks[t.id]
		if sides and not sides.both and not (sides.A and sides.H) then t.side = next(sides) end
	end
end

----------------------------------------------------------------------------
-- Write it
----------------------------------------------------------------------------
local itemOf = {}
local bound = {} -- recipe items that can't be traded
for id, rest in text[root .. "/.config/exports/ItemDB.lua"]:gmatch("%[(%d+)%]={([^\n]*)") do
	bound[tonumber(id)] = rest:find("%f[%w]b=[14]") ~= nil
end
local CITY = { [1453] = "A", [1455] = "A", [1457] = "A", [1454] = "H", [1456] = "H", [1458] = "H" }
for item, spell in pairs(recipeItems) do itemOf[spell] = math.min(itemOf[spell] or item, item) end
local ids = {}
local all = {}
for spell in pairs(sources) do all[spell] = true end
for spell in pairs(trainer) do all[spell] = true end
for spell in pairs(quest) do all[spell] = true end
for spell in pairs(itemOf) do all[spell] = true end
for spell in pairs(all) do ids[#ids + 1] = spell end
table.sort(ids)
local out = {}
local function P(...) out[#out + 1] = string.format(...) end
P("-- Where to get each recipe. Made by tools/sources.lua: don't edit by hand.")
P("-- From AllTheThings' WoW Forever data (github.com/ATTWoWAddon/AllTheThings), used under its licence:")
local lic = io.open(root:gsub("/%.contrib/.*$", "") .. "/LICENSE")
for line in lic:lines() do P("%s", ("-- " .. line):gsub("%s+$", "") .. "") end
P("-- Who takes each quest, and where some of the enemies are, is from pfQuest (github.com/shagu/pfQuest), under the same")
P("-- licence: Copyright (c) 2017-2021 Eric Mauser (Shagu)")
P("local _, ns = ...")
P("-- [recipe] = { skill it needs, recipe item, { kind, who, place, x, y, note, side, more }, ... }")
P("-- kind: T trainer, V vendor, Q quest, D dungeon, M enemies in the open world, W world drop, C other, A can be traded. side: A or H, if only one\n-- faction can. place: a map id or a name. more: a quest's id, or for any trainer the list in ns.Teachers.")
P("ns.Sources = {")
local ORDER = { T = 1, V = 2, Q = 3, D = 4, M = 5, W = 6, C = 7, A = 8 }
local function Lua(v) if v == nil then return "nil" elseif type(v) == "string" then return string.format("%q", v) else return tostring(v) end end
local count = { recipes = 0, none = 0 }
for _, spell in ipairs(ids) do
	local list = sources[spell] or {}
	if trainer[spell] and general[spell] then
		list[#list + 1] = { kind = "T", more = general[spell], notes = {} }
	elseif special[spell] and #list == 0 then
		for _, t in ipairs(teachers[special[spell]] or {}) do
			local map = t.map and MAPS[t.map]
			if type(map) == "number" then
				list[#list + 1] = { kind = "T", who = t.who, place = map, x = t.x, y = t.y, side = t.side, notes = {} }
			end
		end
		if #list == 0 and trainer[spell] then
			list[1] = { kind = "T", notes = { "only some trainers teach this" } }
		end
	end
	if FLOOR[spell] then itemOf[spell] = nil end
	if #list > 0 and itemOf[spell] and bound[itemOf[spell]] == false then list[#list + 1] = { kind = "A", notes = {} } end
	for _, o in ipairs(list) do
		if o.kind == "V" and not o.side then o.side = CITY[o.place] end
	end
	-- "Most profession supply vendors" says nothing once some are known by name on both sides
	local known = {}
	for _, o in ipairs(list) do
		if o.kind == "V" and o.place then known[o.side or "both"] = true end
	end
	for i = #list, 1, -1 do
		if list[i].who == "Most profession supply vendors" and (known.both or known.A and known.H) then table.remove(list, i) end
	end
	for i, o in ipairs(list) do o.i = i + (o.kind == "V" and not CITY[o.place] and 1000 or 0) end -- cities first
	table.sort(list, function(a, b) if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end return a.i < b.i end)
	local parts = {}
	for _, o in ipairs(list) do
		count[o.kind] = (count[o.kind] or 0) + 1
		local note = #o.notes > 0 and table.concat(o.notes, ", ") or nil
		local f = { Lua(o.kind), Lua(o.who), Lua(o.place), Lua(o.x), Lua(o.y), Lua(note), Lua(o.side), Lua(o.more) }
		while f[#f] == "nil" do f[#f] = nil end
		parts[#parts + 1] = "{" .. table.concat(f, ",") .. "}"
	end
	count.recipes = count.recipes + 1
	if #parts == 0 then count.none = count.none + 1 end
	P("[%d]={%d,%d%s},", spell, skills[spell] or 0, itemOf[spell] or 0, #parts > 0 and "," .. table.concat(parts, ",") or "")
end
P("}")

local function Row(...)
	local f = {}
	for i = 1, select("#", ...) do f[i] = Lua((select(i, ...))) end
	while f[#f] == "nil" do f[#f] = nil end
	return "{" .. table.concat(f, ",") .. "}"
end
local function Sorted(t) local k = {} for id in pairs(t) do k[#k + 1] = id end table.sort(k) return k end
local groups, wanted = {}, {}
for _, spell in ipairs(ids) do
	for _, o in ipairs(sources[spell] or {}) do
		if o.kind == "T" and o.more then groups[o.more] = true elseif o.kind == "Q" and o.more then wanted[o.more] = true end
	end
	if trainer[spell] and general[spell] then groups[general[spell]] = true end
end
local inDungeon = {} -- dungeons with a trainer in them
P("-- Who teaches the recipes any trainer does: { who, map, x, y, side }")
P("ns.Teachers = {")
for _, g in ipairs(Sorted(groups)) do
	local rows = {}
	for _, t in ipairs(teachers[g] or {}) do
		local map = t.map and MAPS[t.map]
		if not map and t.map and t.who ~= "?" and not t.x then rows[#rows + 1] = Row(t.who, t.map, nil, nil, t.side); inDungeon[t.map] = true end
		if map and MAPS[map] and t.who ~= "?" then rows[#rows + 1] = Row(t.who, map, t.x, t.y, t.side or CITY[map]) end
	end
	count.teachers = (count.teachers or 0) + #rows
	if #rows == 0 then io.stderr:write("nobody teaches ", g, "\n") end
	P("%s={%s},", g, table.concat(rows, ","))
end
P("}")

-- The quests that give a recipe, and those that come before them
local function Before(id)
	local q, list = quests[id], {}
	for _, prev in ipairs(q.t.sourceQuests or { q.t.sourceQuest }) do
		local p = quests[prev]
		if p and prev ~= id and not p.t.isBreadcrumb and not (p.side and q.side and p.side ~= q.side) then list[#list + 1] = prev end
	end
	return list
end
local todo = Sorted(wanted)
while #todo > 0 do
	local id = table.remove(todo)
	if quests[id] then
		for _, prev in ipairs(Before(id)) do
			if not wanted[prev] then wanted[prev] = true; todo[#todo + 1] = prev end
		end
	end
end
P("-- [quest] = { name, giver, map, x, y, side, level, { quests before it }, { { objective, map, x, y, enemy, 1 if it drops something }, ... }, { who takes it, map, x, y } }")
P("ns.Quests = {")
for _, id in ipairs(Sorted(wanted)) do
	local q = quests[id]
	if q then
		count.quests = (count.quests or 0) + 1
		local at, goals = q.at or {}, {}
		if type(at[3]) ~= "number" or not MAPS[at[3]] then at = {} end
		for _, o in ipairs(q.t.groups or q.t.g or {}) do
			if rawget(o, "fn") == "objective" and type(o.id) == "number" then
				local own = o.t or {}
				local where, prov = Coord(own) or {}, rawget(own, "provider") or {}
				if type(where[3]) ~= "number" or not MAPS[where[3]] then where = {} end
				local enemy = prov[1] == "n" and NpcName(prov[2]) or List(Creatures({ cr = rawget(own, "cr"), crs = rawget(own, "crs") }), 1)
				if not where[3] then
					local target = prov[1] == "n" and prov[2] or Creatures({ cr = rawget(own, "cr"), crs = rawget(own, "crs") })[1]
					local spot = target and (Stands(target, at[3]) or Crowd("units", target, at[3]) or Stands(target)) or prov[1] == "o" and Crowd("objects", prov[2], at[3])
					if spot then where = { spot[2], spot[3], spot[1] }; count.targets = (count.targets or 0) + 1 end
				end
				goals[#goals + 1] = Row(o.id, where[3], where[1], where[2], enemy, prov[1] == "i" and enemy and 1 or nil)
			end
		end
		local ends, taker = (pfDB.quests.data[id] or {})["end"] or {}, {}
		for _, kind in ipairs({ "U", "O" }) do
			for _, who in ipairs(ends[kind] or {}) do
				local db = kind == "U" and "units" or "objects"
				local spot = Crowd(db, who, at[3])
				if kind == "U" then spot = Stands(who, spot and spot[1]) or spot or Stands(who) end
				local called = kind == "U" and NpcName(who) or pfDB[db].enUS[who]
				if not taker[1] and called then taker = { called, spot and spot[1], spot and spot[2], spot and spot[3] } end
			end
		end
		if taker[1] then count.takers = (count.takers or 0) + 1 end
		local lvl = q.t.lvl
		if type(lvl) == "table" then lvl = lvl[1] end
		P("[%d]={%s,%s,%s,%s,%s,%s,%s,{%s},{%s}%s},", id, Lua(q.name), Lua(q.giver), Lua(at[3]), Lua(at[1]), Lua(at[2]), Lua(q.side),
			Lua(type(lvl) == "number" and lvl or nil), table.concat(Before(id), ","), table.concat(goals, ","), taker[1] and "," .. Row(table.unpack(taker, 1, 4)) or "")
	else io.stderr:write("no quest ", id, "\n") end
end
P("}")

-- Blackrock Mountain's doors are inside it, on a map the game doesn't have: this is the way in from Searing Gorge
for _, name in ipairs({ "Blackrock Depths", "Blackrock Spire", "Molten Core", "Blackwing Lair" }) do
	entrances[name] = entrances[name] or { 1427, 34.8, 85.0 }
end
P("-- The way into each dungeon: { map, x, y }")
P("ns.Entrances = {")
local seen = inDungeon
-- New to Forever and not in AllTheThings yet: as several players' guides give them, not checked in the game
entrances["Barrow Deeps"] = entrances["Barrow Deeps"] or { 2482, 70.0, 62.0 }
entrances["Krol'dok Stronghold"] = entrances["Krol'dok Stronghold"] or { 2548, 37.5, 37.2 }
for _, spell in ipairs(ids) do
	for _, o in ipairs(sources[spell] or {}) do
		if type(o.place) == "string" then
			for name in (o.place .. ", "):gmatch("(.-), ") do seen[name] = true end
		end
	end
end
for _, name in ipairs(Sorted(seen)) do
	if entrances[name] then P("[%q]=%s,", name, Row(table.unpack(entrances[name]))) else io.stderr:write("no way in: ", name, "\n") end
end
P("}")

-- One auctioneer in each city, near the middle of them. pfQuest's Stormwind map is the old one: the sum turns its places into
-- the ones on the game's map now, worked out from 68 people both have (half of them within 0.6).
P("-- Auction houses: { map, x, y, side, city }")
P("ns.Auctions = {")
for _, a in ipairs({ { 8724, 1637, 1454, "H", "Orgrimmar" }, { 8722, 1638, 1456, "H", "Thunder Bluff" }, { 8672, 1497, 1458, "H", "Undercity" },
	{ 8719, 1519, 1453, "A", "Stormwind" }, { 8720, 1537, 1455, "A", "Ironforge" }, { 8723, 1657, 1457, "A", "Darnassus" } }) do
	for _, at in pairs(pfDB.units.data[a[1]].coords) do
		if at[3] == a[2] then
			local x, y = at[1], at[2]
			if a[2] == 1519 then x, y = 0.7445 * x + 21.26, 0.7703 * y + 24.10 end
			P("%s,", Row(a[3], math.floor(x * 10 + 0.5) / 10, math.floor(y * 10 + 0.5) / 10, a[4], a[5]))
		end
	end
end
P("}")

P("-- [flight point] = { name, map, x, y, side, flight master }")
P("ns.Flights = {")
local called = {}
for _, row in ipairs(Csv("TaxiNodes")) do called[tonumber(row.ID)] = row.Name_lang end
for _, id in ipairs(Sorted(flights)) do
	local f = flights[id]
	if MAPS[f[1]] and called[id] then
		count.flights = (count.flights or 0) + 1
		P("[%d]=%s,", id, Row(called[id], f[1], f[2], f[3], f[5] or CITY[f[1]], f[4]))
	else io.stderr:write("left out flight point ", id, " ", tostring(called[id]), "\n") end
end
P("}")
io.write(table.concat(out, "\n"), "\n")
for k, v in pairs(count) do io.stderr:write(k, "=", v, " ") end
io.stderr:write("\nenemies and vendors placed: ", found, "\nfiles skipped: ", bad, "\n")
