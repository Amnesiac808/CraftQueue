-- What things cost and bring: the prices of an auction house addon you use, through its public functions, and what vendors
-- charge. All in copper. Without such an addon only vendor goods have a price, and everything else in CraftQueue still works.
local _, ns = ...
local Data = ns.Data
local Money = {}
ns.Money = Money

local CUT = 0.95 -- the auction house keeps 5% of a sale
local FRESH = 24 * 3600 -- a lowest price older than this says little about now
local CHANCE = { [0] = 1, 0.75, 0.25 } -- of a skill-up: orange, yellow, green. About right, the game doesn't say.

-- What vendors charge for one of the common goods they never run out of, without a reputation discount. Prices seen at a
-- merchant replace these, with yours.
local VENDOR = {
	[159] = 5, [1179] = 25, [1645] = 400, [2320] = 10, [2321] = 100, [2324] = 25, [2325] = 1000, [2593] = 150, [2594] = 1500,
	[2595] = 2000, [2596] = 120, [2604] = 50, [2605] = 100, [2678] = 2, [2692] = 40, [2880] = 100, [2901] = 10, [3371] = 4,
	[3372] = 40, [3466] = 2000, [3713] = 160, [3857] = 500, [4289] = 50, [4291] = 500, [4340] = 350, [4341] = 500,
	[4342] = 2500, [4399] = 200, [4400] = 2000, [4470] = 38, [5956] = 18, [6217] = 124, [6260] = 50, [6261] = 1000,
	[7005] = 10, [8343] = 2000, [8925] = 500, [10290] = 2500, [10647] = 2000, [10648] = 500, [11291] = 4500,
	[14341] = 5000, [17034] = 200, [17035] = 400, [18256] = 6000, [18567] = 150000,
}
-- Made once every few days, so what you'd make them for isn't what they're worth: Mooncloth, Arcanite, Refined Deeprock Salt.
local SLOW = { [14342] = true, [12360] = true, [15409] = true }

local cache = {}
function Money.Forget()
	cache = {}
end
local function Kept(key, work)
	local hit = cache[key]
	if not hit then
		hit = { work() }
		cache[key] = hit
	end
	return hit[1], hit[2], hit[3]
end

local function Num(ok, v)
	v = ok and tonumber(v) or nil
	return v and v > 0 and v or nil
end
local function Link(item)
	return type(item) == "string"
end

-- Where prices can come from, the best first. api() is what to ask, nil when the addon isn't there. price(api, item) gives
-- the lowest price now, the usual one and the first one's age in seconds, each nil when it can't tell. item is an ID, or a
-- link for gear.
local SOURCES = {
	{
		name = "AuctionMaster",
		api = function()
			local api = AuctionMaster and AuctionMaster.API
			return api and api.GetLowestPrice and (api.GetUsualPrice or api.GetMarketPrice) and api
		end,
		price = function(api, item)
			return Num(pcall(api.GetLowestPrice, item)), Num(pcall(api.GetUsualPrice or api.GetMarketPrice, item)),
				api.GetDataAge and Num(pcall(api.GetDataAge, item))
		end,
		listen = function(api, changed)
			return api.AddDataChangeListener and api.AddDataChangeListener(changed)
		end,
	},
	{
		name = "TradeSkillMaster",
		api = function()
			return TSM_API and TSM_API.GetCustomPriceValue and TSM_API
		end,
		price = function(api, item)
			local ok, key = true, "i:" .. tostring(item)
			if Link(item) then
				ok, key = pcall(api.ToItemString, item)
			end
			if ok and key then
				return Num(pcall(api.GetCustomPriceValue, "DBMinBuyout", key)), Num(pcall(api.GetCustomPriceValue, "DBMarket", key))
			end
		end,
	},
	{
		name = "Auctionator", -- only the lowest price it saw last, whenever that was
		api = function()
			local api = Auctionator and Auctionator.API and Auctionator.API.v1
			return api and api.GetAuctionPriceByItemID and api
		end,
		price = function(api, item)
			local get = Link(item) and api.GetAuctionPriceByItemLink or api.GetAuctionPriceByItemID
			return nil, Num(pcall(get, "CraftQueue", item))
		end,
		listen = function(api, changed)
			return api.RegisterForDBUpdate and api.RegisterForDBUpdate("CraftQueue", changed)
		end,
	},
	{
		name = "Materialist", -- the ones it looked up itself
		api = function()
			return Materialist and Materialist.AHPrice and Materialist
		end,
		price = function(api, item)
			local id = Link(item) and tonumber(item:match("item:(%d+)")) or tonumber(item)
			return nil, id and Num(pcall(api.AHPrice, id, Link(item) and item or nil))
		end,
	},
}

-- The name of the first price addon there is, or nil.
function Money.Ready()
	for _, source in ipairs(SOURCES) do
		if source.api() then
			return source.name
		end
	end
end

-- Calls changed() when one of them has new prices, if it can say so.
local told = {}
function Money.Listen(changed)
	for _, source in ipairs(SOURCES) do
		local api = source.api()
		if api and source.listen and not told[source] then
			told[source] = true
			pcall(source.listen, api, changed)
		end
	end
end

-- The auction house: what one costs to buy now, and what one can be expected to sell for. From the first addon that knows.
-- A lowest price under half the usual one is mostly a single one put up as bait, so the usual price counts instead.
local function Auction(item)
	for _, source in ipairs(SOURCES) do
		local api = item and source.api()
		if api then
			local low, usual, age = source.price(api, item)
			if low and (age and age > FRESH or usual and low < usual / 2) then
				low = nil
			end
			local buy = low or usual
			if buy then
				return buy, math.min(buy, usual or buy)
			end
		end
	end
end

function Money.Vendor(id)
	local seen = ns.db and ns.db.vendor and ns.db.vendor[id]
	return seen or VENDOR[id]
end

-- What one of a material costs: the cheaper of a vendor and the auction house. Returns copper and "vendor" or "ah".
function Money.Each(id)
	return Kept("each" .. id, function()
		local vendor, ah = Money.Vendor(id), (Auction(id))
		if vendor and (not ah or vendor <= ah) then
			return vendor, "vendor"
		elseif ah then
			return ah, "ah"
		end
	end)
end

-- The same, or made from its own materials when you know how and that's cheaper ("make").
local deep = 0
function Money.Material(id)
	return Kept("mat" .. id, function()
		local best, how = Money.Each(id)
		local recipe = not SLOW[id] and deep < 4 and Data.makes[id]
		if recipe then
			deep = deep + 1
			local cost = Money.Cost(recipe)
			deep = deep - 1
			cost = cost and cost / Data.Recipe(recipe).made
			if cost and (not best or cost < best) then
				return cost, "make"
			end
		end
		return best, how
	end)
end

-- The materials for making a recipe once. Nil and the first material without a price if there is one.
function Money.Cost(recipe)
	return Kept("cost" .. recipe, function()
		local sum, slots = 0, Data.Recipe(recipe).slots
		if #slots == 0 then
			return
		end
		for _, slot in ipairs(slots) do
			local best
			for _, id in ipairs(slot.ids) do
				local one = Money.Material(id)
				best = one and math.min(best or one, one) or best
			end
			if not best then
				return nil, slot.id
			end
			sum = sum + best * slot.need
		end
		return sum
	end)
end

-- What making a recipe once brings. Returns copper after the cut and "ah" or "vendor", or nil and why not:
-- "none" (an enchant), "bound", "loading", "price".
function Money.Brings(recipe)
	return Kept("brings" .. recipe, function()
		local f = Data.Recipe(recipe)
		if not f.out or not Data.Queueable(recipe) then
			return nil, "none"
		end
		local link = "item:" .. f.out -- gear is priced by its link
		if C_TradeSkillUI.GetRecipeOutputItemData then
			local ok, out = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipe)
			link = ok and out and out.hyperlink or link
		end
		local name, _, _, _, _, _, _, _, _, _, sell, _, _, bind = C_Item.GetItemInfo(f.out)
		if not name then
			Data.ItemName(f.out) -- asks the game for it
			return nil, "loading"
		end
		sell = (tonumber(sell) or 0) * f.made
		local bound = bind == 1 or bind == 4
		local ah
		if not bound then
			local _, one = Auction(f.out)
			if not one then
				_, one = Auction(link)
			end
			ah = one and one * f.made * CUT
		end
		if ah and ah >= sell then
			return ah, "ah"
		elseif sell > 0 and (ah or bound) then
			return sell, "vendor"
		end
		return nil, bound and "bound" or "price"
	end)
end

function Money.Profit(recipe)
	local brings, cost = Money.Brings(recipe), Money.Cost(recipe)
	return brings and cost and brings - cost or nil
end

local function FromSite()
	local crafts = type(WowAhFeedBargains) == "table" and WowAhFeedBargains.crafts
	return type(crafts) == "table" and type(crafts.list) == "table" and crafts or nil
end
function Money.HasBest()
	return FromSite() ~= nil or Money.Ready() ~= nil
end

-- The crafts in the open profession worth making now, best first. From a price site's list if another addon has brought one
-- (it also knows how well things sell), else those your price addon gives a profit on. Nil with neither to ask.
-- { site = true or nil, at = when its prices were read, list = recipes, by = { [recipe] = { profit, and from the site
-- cost, postAt, sellThrough, perDay, units, note } }, others = { [profession] = how many more there } }
function Money.Best()
	local best = { list = {}, by = {}, others = {} }
	local crafts = FromSite()
	if crafts then
		best.site, best.at = true, tonumber(crafts.at)
		local me = ns.Queue.Mine().name
		for _, e in ipairs(crafts.list) do
			if (e.char == nil or e.char == me) and e.recipeId and tonumber(e.profit) and not best.by[e.recipeId] then
				local r = Data.byId[e.recipeId]
				if r and r.learned and Data.Queueable(r.id) then
					best.list[#best.list + 1] = r
					best.by[r.id] = e
				elseif not r and e.prof and e.prof ~= Data.prof then
					best.others[e.prof] = (best.others[e.prof] or 0) + 1
				end
			end
		end
		return best
	elseif not Money.Ready() then
		return
	end
	for _, r in ipairs(Data.list) do
		local profit = r.learned and Data.Queueable(r.id) and Money.Profit(r.id)
		if profit and profit > 0 then
			best.list[#best.list + 1] = r
			best.by[r.id] = { profit = profit }
		end
	end
	table.sort(best.list, function(a, b)
		local x, y = best.by[a.id].profit, best.by[b.id].profit
		if x ~= y then
			return x > y
		end
		return a.id < b.id
	end)
	return best
end

-- What one skill-up costs with a recipe you know, on average: the materials less what a vendor gives for the result.
function Money.SkillUp(r)
	local chance = r.learned and CHANCE[r.color]
	local cost = chance and Money.Cost(r.id)
	if not cost then
		return
	end
	local f = Data.Recipe(r.id)
	local back = f.out and Data.Queueable(r.id) and tonumber((select(11, C_Item.GetItemInfo(f.out)))) or 0
	return math.max(cost - back * f.made, 0) / chance
end

-- What it costs to buy a list of { id, n }. Returns the sum and how many of them have no price.
function Money.Total(list)
	local sum, unknown = 0, 0
	for _, t in ipairs(list) do
		local each = Money.Each(t.id)
		if each then
			sum = sum + each * t.n
		else
			unknown = unknown + 1
		end
	end
	return sum, unknown
end

-- "12g 30s": the two biggest coins.
function Money.Text(copper)
	local sign = copper < 0 and "-" or ""
	copper = math.floor(math.abs(copper) + 0.5)
	if copper >= 10000 then
		copper = math.floor(copper / 100 + 0.5) * 100
	end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local out = {}
	if g > 0 then
		out[#out + 1] = g .. "g"
	end
	if s > 0 then
		out[#out + 1] = s .. "s"
	end
	if c > 0 or #out == 0 then
		out[#out + 1] = c .. "c"
	end
	return (copper > 0 and sign or "") .. table.concat(out, " ")
end

-- At a merchant: remembers what it charges for goods it doesn't run out of.
function Money.ReadMerchant()
	local count = GetMerchantNumItems and GetMerchantNumItems() or 0
	local read = C_MerchantFrame and C_MerchantFrame.GetItemInfo
	if not read or not ns.db then
		return
	end
	ns.db.vendor = ns.db.vendor or {}
	for i = 1, count do
		local id, info = GetMerchantItemID(i), read(i)
		if id and info and (info.price or 0) > 0 and info.numAvailable == -1 and not info.hasExtendedCost then
			ns.db.vendor[id] = info.price / math.max(info.stackCount or 1, 1)
		end
	end
	Money.Forget()
end
