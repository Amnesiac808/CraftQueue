-- Reads the open profession: its recipes, what each takes and makes, and how many your bags allow.
local _, ns = ...
local Data = { list = {}, byId = {}, makes = {} }
ns.Data = Data
-- Money.lua takes this one's place. After an update the game only finds a new file once it's restarted, so until then
-- there are no prices instead of errors.
ns.Money = setmetatable({ missing = true }, { __index = function() return function() end end })

-- What never changes about a recipe, read once a session.
local fixed = {}
function Data.Recipe(id)
	local f = fixed[id]
	if f then
		return f
	end
	f = { slots = {}, made = 1 }
	local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, id, false)
	if not ok or not s then
		return f
	end
	f.kind = s.recipeType
	f.out = s.outputItemID
	f.made = math.max(tonumber(s.quantityMin) or 1, 1)
	for _, slot in ipairs(s.reagentSlotSchematics or {}) do
		local need, ids = tonumber(slot.quantityRequired) or 0, {}
		for _, r in ipairs(slot.reagents or {}) do
			ids[#ids + 1] = r.itemID
		end
		if slot.required ~= false and need > 0 and ids[1] then
			f.slots[#f.slots + 1] = { id = ids[1], ids = ids, need = need }
		end
	end
	if #f.slots > 0 then
		fixed[id] = f
	end
	return f
end

-- Cast on an item, yours or one in the trade window.
function Data.IsEnchant(id)
	return Data.Recipe(id).kind == Enum.TradeskillRecipeType.Enchant
end

-- What you have that an enchant can go on, as the game sees it: worn first. { guid, at = its place, name, icon, worn, quality }
function Data.Targets(id)
	local list = {}
	for _, guid in ipairs(C_TradeSkillUI.GetEnchantItems and C_TradeSkillUI.GetEnchantItems(id) or {}) do
		local at = C_Item.GetItemLocation(guid)
		if at and C_Item.DoesItemExist(at) then
			list[#list + 1] = { guid = guid, at = at, name = C_Item.GetItemName(at) or "...", icon = C_Item.GetItemIcon(at),
				worn = at:IsEquipmentSlot(), quality = C_Item.GetItemQuality(at) }
		end
	end
	table.sort(list, function(a, b)
		if a.worn ~= b.worn then
			return a.worn
		elseif a.name ~= b.name then
			return a.name < b.name
		end
		return a.guid < b.guid
	end)
	return list
end

-- Only things made for your bags can be queued: an enchant or a salvage needs an item picked each time.
function Data.Queueable(id)
	local kind = Data.Recipe(id).kind
	return kind == nil or kind == Enum.TradeskillRecipeType.Item
end

-- Counts the bags only: on Forever nothing can be crafted from the bank. Kept for one redraw (Data.Forget).
local bags = {}
function Data.Forget()
	bags = {}
end
function Data.InBags(slot)
	local n = 0
	for _, id in ipairs(slot.ids) do
		bags[id] = bags[id] or C_Item.GetItemCount(id) or 0
		n = n + bags[id]
	end
	return n
end
function Data.InBank(slot)
	local n = 0
	for _, id in ipairs(slot.ids) do
		n = n + math.max((C_Item.GetItemCount(id, true) or 0) - (C_Item.GetItemCount(id) or 0), 0)
	end
	return n
end

function Data.Craftable(id)
	local most
	for _, slot in ipairs(Data.Recipe(id).slots) do
		local n = math.floor(Data.InBags(slot) / slot.need)
		most = most and math.min(most, n) or n
	end
	return most or C_TradeSkillUI.GetCraftableCount(id) or 0
end

-- An item's name, or nil while the game fetches it (GET_ITEM_INFO_RECEIVED redraws).
function Data.ItemName(id)
	local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or (C_Item.GetItemInfo(id))
	if not name and C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(id)
	end
	return name
end

function Data.Profession()
	local base = C_TradeSkillUI.GetBaseProfessionInfo()
	if base and base.professionID and base.professionID > 0 then
		return base.professionID, base.professionName
	end
end

function Data.Skill()
	for _, name in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
		local info = C_TradeSkillUI[name] and C_TradeSkillUI[name]()
		if info and (info.maxSkillLevel or 0) > 0 then
			Data.level, Data.most = info.skillLevel, info.maxSkillLevel
			break
		end
	end
	return Data.level, Data.most -- the last ones read when no profession is open
end

-- A linked list, a guildmate's profession or an NPC's opens the same window. Those stay in the game's own.
function Data.NotYours()
	for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting", "IsRuneforging" }) do
		local check = C_TradeSkillUI[name]
		if check then
			local ok, yes = pcall(check)
			if ok and yes then
				return true
			end
		end
	end
	return false
end

-- Season of Discovery's leftovers, a heading in each profession. They can't be learned on Forever.
local SOD = { [2592] = true, [2593] = true, [2594] = true, [2595] = true, [2596] = true, [2597] = true, [2598] = true }

local function Category(id)
	local ok, c = pcall(C_TradeSkillUI.GetCategoryInfo, id or 0)
	c = ok and c or nil
	local parent
	if c and c.parentCategoryID and c.parentCategoryID ~= 0 then
		local ok2, p = pcall(C_TradeSkillUI.GetCategoryInfo, c.parentCategoryID)
		parent = ok2 and p or nil
	end
	return {
		name = c and c.name and c.name ~= "" and c.name or "Other",
		order = (parent and parent.uiOrder or c and c.uiOrder or 999) * 1000 + (parent and c.uiOrder or 0),
		sod = SOD[id] or (c and SOD[c.parentCategoryID]) or false,
	}
end

-- Reads the whole list. False while the game is still loading it.
function Data.Read()
	if C_TradeSkillUI.IsDataSourceChanging and C_TradeSkillUI.IsDataSourceChanging() then
		return false
	end
	local prof, profName = Data.Profession()
	local ids = C_TradeSkillUI.GetAllRecipeIDs()
	if not prof or not ids or #ids == 0 then
		return false
	end
	local list, byId, makes, cats = {}, {}, {}, {}
	for _, id in ipairs(ids) do
		local info = C_TradeSkillUI.GetRecipeInfo(id)
		if info and info.name and not info.isDummyRecipe and not info.isGatheringRecipe and not info.isRecraft then
			local catId = info.categoryID or 0
			cats[catId] = cats[catId] or Category(catId)
			local cat = cats[catId]
			local learned = info.learned and true or false
			if learned or not cat.sod then
				local r = {
					id = id,
					name = info.name,
					icon = info.icon,
					learned = learned,
					color = tonumber(info.relativeDifficulty) or 3, -- 0 orange, 1 yellow, 2 green, 3 grey
					grey = (tonumber(info.maxTrivialLevel) or 0) > 0 and info.maxTrivialLevel or nil,
					link = info.hyperlink,
					cat = cat.name,
					order = cat.order,
				}
				list[#list + 1] = r
				byId[id] = r
				local out = learned and Data.Queueable(id) and Data.Recipe(id).out
				if out then
					makes[out] = makes[out] or id
				end
			end
		end
	end
	Data.list, Data.byId, Data.makes = list, byId, makes
	if prof ~= Data.prof then
		Data.level, Data.most = nil, nil
	end
	Data.prof, Data.profName = prof, profName
	return true
end

-- Where a recipe comes from (Sources.lua): the places your faction can use first. Returns the list, the skill it needs,
-- the recipe's item, and the kind to show in short: a letter, "A only"/"H only" when it's the other faction's, or nil.
local from = {}
function Data.From(id)
	local f = from[id]
	if not f then
		local raw = ns.Sources and ns.Sources[id] or {} -- no list until the game is restarted after an update
		local side = UnitFactionGroup("player") == "Alliance" and "A" or "H"
		f = { list = {}, skill = raw[1] or 0, item = (raw[2] or 0) > 0 and raw[2] or nil, kinds = {} }
		local theirs = {}
		for i = 3, #raw do
			local src = raw[i]
			if src[7] and src[7] ~= side then
				theirs[#theirs + 1] = src
			else
				f.list[#f.list + 1] = src
				f.kinds[src[1]] = true
			end
		end
		f.kind = f.list[1] and f.list[1][1]
		if theirs[1] and (not f.kind or f.kind == "A") then
			f.kind = theirs[1][7] .. " only"
		end
		for _, src in ipairs(theirs) do
			f.list[#f.list + 1] = src
		end
		from[id] = f
	end
	return f
end

-- Where to go for one place in the list: { { map, x, y, dungeon }, ... }, the way in where it's inside a dungeon. Empty when
-- it's only known to a zone, or not at all.
local OTHERS = { ["Ragefire Chasm"] = "A", ["The Stockade"] = "H" } -- in the other side's city: no use to them
function Data.Spots(src)
	local place, list = src[3], {}
	if type(place) == "number" then
		list[1] = src[4] and { place, src[4], src[5] } or nil
	elseif place and ns.Entrances then
		local side = UnitFactionGroup("player") == "Alliance" and "A" or "H"
		for name in (place .. ", "):gmatch("(.-), ") do -- any of several dungeons
			local door = ns.Entrances[name]
			if door and (OTHERS[name] ~= side or name == place) then
				list[#list + 1] = { door[1], door[2], door[3], name }
			end
		end
	end
	return list
end

-- The rows to show: headings { head = name, n = } and recipes, in order. opts: search, show ("known", "missing" or
-- "all"), canMake, skillUps, from (a kind of source, or "?" for unknown), skill (only what your
-- skill is high enough for), sort ("type", "skill", "name", "profit" or "skill-up": the last two are
-- by money, best first), folded = { [heading] = true }, best (Money.Best(): only those, whatever else is set but search).
function Data.Rows(opts)
	local words = {}
	for word in (opts.search or ""):lower():gmatch("%S+") do
		words[#words + 1] = word
	end
	local function Matches(r)
		if #words == 0 then
			return true
		end
		local text = r.name:lower()
		for _, slot in ipairs(Data.Recipe(r.id).slots) do
			text = text .. " " .. (Data.ItemName(slot.id) or ""):lower()
		end
		for _, word in ipairs(words) do
			if not text:find(word, 1, true) then
				return false
			end
		end
		return true
	end
	if opts.best then -- the crafts worth making, in their own order
		local rows = {}
		for _, r in ipairs(opts.best.list) do
			if Matches(r) then
				rows[#rows + 1] = r
			end
		end
		return rows, #rows
	end
	local missing = opts.show == "missing"
	local level = Data.Skill() or 0
	local function Found(r)
		local f = Data.From(r.id)
		return (not opts.skill or f.skill <= level)
			and (not opts.from or (opts.from == "?" and not f.kind) or f.kinds[opts.from] or false)
	end
	local picked = {}
	for _, r in ipairs(Data.list) do
		if
			(opts.show == "all" or r.learned == (opts.show ~= "missing"))
			and (missing or not opts.skillUps or r.color < 3)
			and (missing or not opts.canMake or (r.learned and Data.Craftable(r.id) > 0))
			and (not missing or Found(r))
			and Matches(r)
		then
			picked[#picked + 1] = r
		end
	end
	local sort = opts.sort or "type"
	if sort == "skill-up" and missing then
		sort = "type"
	end
	local worth = {}
	if sort == "profit" or sort == "skill-up" then
		local kept = {}
		for _, r in ipairs(picked) do
			if sort == "profit" then
				worth[r] = ns.Money.Profit(r.id)
				kept[#kept + 1] = r
			elseif r.learned and r.color < 3 then -- only what still gives one
				local cost = ns.Money.SkillUp(r)
				worth[r] = cost and -cost
				kept[#kept + 1] = r
			end
		end
		picked = kept
	end
	table.sort(picked, function(a, b)
		if worth[a] ~= worth[b] then -- those without a price go last
			return worth[b] == nil or worth[a] ~= nil and worth[a] > worth[b]
		elseif sort == "type" and a.order ~= b.order then
			return a.order < b.order
		elseif sort == "type" and a.cat ~= b.cat then
			return a.cat < b.cat
		elseif sort ~= "name" and missing then
			local x, y = Data.From(a.id).skill, Data.From(b.id).skill
			if x ~= y then
				return x > y
			end
		elseif sort ~= "name" and a.color ~= b.color then
			return a.color < b.color
		elseif sort ~= "name" and (a.grey or 0) ~= (b.grey or 0) then
			return (a.grey or 0) > (b.grey or 0)
		end
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.id < b.id
	end)
	if sort ~= "type" then
		return picked, #picked
	end
	local rows, head = {}, nil
	for _, r in ipairs(picked) do
		if not head or head.head ~= r.cat then
			head = { head = r.cat, n = 0, folded = #words == 0 and opts.folded and opts.folded[r.cat] or false }
			rows[#rows + 1] = head
		end
		head.n = head.n + 1
		if not head.folded then
			rows[#rows + 1] = r
		end
	end
	return rows, #picked
end
