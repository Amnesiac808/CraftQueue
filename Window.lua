-- The window: recipes on the left, the picked one in the middle, the queue on the right.
local _, ns = ...
local Style, Data, Queue = ns.Style, ns.Data, ns.Queue
local C = Style.C
local Money = ns.Money
local Route = ns.Route -- nil after an update, until the game is restarted

local W, H, PAD, TOP = 976, 656, 12, 84
local LEFT_W, MID_W, RIGHT_W = 320, 312, 296
local MID_X, RIGHT_X = PAD + LEFT_W + 12, PAD + LEFT_W + 12 + MID_W + 12
local COLORS = { [0] = { 1, 0.55, 0.3 }, { 0.95, 0.9, 0.3 }, { 0.4, 0.8, 0.4 }, { 0.62, 0.62, 0.65 } }
local CHANCE = { [0] = "Orange: gives a skill-up", "Yellow: usually gives a skill-up", "Green: sometimes gives a skill-up", "Grey: no more skill-ups" }

local KINDS = {
	{ "T", "Trainer" }, { "V", "Vendor" }, { "Q", "Quest" }, { "D", "Dungeon" }, { "M", "Enemy drop" }, { "W", "World drop" },
	{ "A", "Auction house" }, { "C", "Other" }, { "?", "Unknown" },
}
local SORTS = {
	{ "type", "Type" }, { "skill", "Skill" }, { "name", "Name" }, { "profit", "Profit" },
	{ "skill-up", "Cheapest skill-up" },
}
local KIND = { ["A only"] = "Alliance only", ["H only"] = "Horde only" }
for _, k in ipairs(KINDS) do
	KIND[k[1]] = k[2]
end

local win, back
local picked -- the recipe in the middle
local lastPicked = {} -- by profession, this session
local offsets = {}
local ShowRoute, ShowQueue, OpenTab
local best -- what Money.Best() said, while Best crafts is open

----------------------------------------------------------------------------
-- Small parts
----------------------------------------------------------------------------
local function Tip(frame, title, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(title, 1, 1, 1)
		if text then
			GameTooltip:AddLine(text, nil, nil, nil, true)
		end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function ItemTip(self, id)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(id)
	GameTooltip:Show()
end

-- Shift-click puts a link in the chat box, ctrl-click tries it on. True if it was one of those.
local function LinkClick(link)
	return link and IsModifiedClick() and HandleModifiedItemClick(link) or false
end

-- The game's own link for a recipe, as its window gives it.
local function RecipeLink(r)
	local link = r and r.id and C_TradeSkillUI.GetRecipeLink and C_TradeSkillUI.GetRecipeLink(r.id)
	return link or r and r.link
end

-- Puts something in the chat box you're typing in. An addon that opens the box itself can break chat later on, so without
-- one it waits for you to open it.
local held, heldAt
local function PutInChat(text, note)
	local search = not ChatFrameUtil.GetActiveWindow() and AuctionHouseFrame and AuctionHouseFrame:IsVisible() -- takes links too
	if not search and ChatFrameUtil.InsertLink(text) then
		held = nil
		return Queue.Say("It's in the chat box." .. (note and " " .. note or ""))
	end
	held, heldAt = text, GetTime()
	Queue.Say("Press Enter to put it in chat." .. (note and " " .. note or ""))
end
if ChatFrameUtil.ActivateChat then
	hooksecurefunc(ChatFrameUtil, "ActivateChat", function()
		if held then
			C_Timer.After(0.05, function() -- once the game has emptied the box
				local text = held
				held = nil
				if text and GetTime() - heldAt < 60 then
					ChatFrameUtil.InsertLink(text)
				end
			end)
		end
	end)
end

-- "recipe": the picked one. "prof": the whole profession, which the game only gives while it's open. That link has no recipes in it: the game asks for them when someone clicks it, and often gets no answer.
local function LinkInChat(what)
	if what == "recipe" then
		local link = RecipeLink(picked)
		if not link then
			return Queue.Say("Pick a recipe first.")
		end
		return PutInChat(link)
	elseif not ns.isOpen then
		return Queue.Say(("Open %s first."):format(Data.profName or "it"))
	end
	local can = C_TradeSkillUI.CanTradeSkillListLink
	local link = (not can or can()) and C_TradeSkillUI.GetTradeSkillListLink and C_TradeSkillUI.GetTradeSkillListLink()
	if not link then
		return Queue.Say(("The game won't link %s. Link one recipe instead."):format(Data.profName or "this"))
	end
	PutInChat(link, "It might not open for everyone.")
end

-- Clicking a whole profession's link in chat often does nothing at all. This says so, and notes it in the log.
hooksecurefunc("SetItemRef", function(link)
	local id = not (issecretvalue and issecretvalue(link)) and type(link) == "string" and link:match("^trade:([^:]+):")
	if not id then
		return
	end
	local mine = id == UnitGUID("player")
	C_Timer.After(3, function()
		local opened = ns.isOpen and (mine or Data.NotYours())
		Queue.Log("link", mine and "mine" or "theirs", link, opened and "opened" or "didn't open")
		if not opened then
			print("CraftQueue: that profession didn't open. Ask for a link to one recipe.")
		end
	end)
end)

-- A scrolling list. make(row) builds a row's parts; fill(row, thing, index) puts something in it.
local function List(parent, width, height, rowHeight, make, fill)
	local list = CreateFrame("Frame", nil, parent)
	list:SetSize(width, height)
	Style.Inset(list)
	list.rows, list.things = {}, {}
	local count = math.floor((height - 4) / rowHeight)
	for i = 1, count do
		local row = CreateFrame("Button", nil, list)
		row:SetSize(width - 14, rowHeight)
		row:SetPoint("TOPLEFT", 2, -2 - (i - 1) * rowHeight)
		row.glow = row:CreateTexture(nil, "HIGHLIGHT")
		row.glow:SetAllPoints()
		row.glow:SetColorTexture(1, 1, 1, 0.06)
		make(row)
		list.rows[i] = row
	end
	local thumb = CreateFrame("Button", nil, list)
	thumb:SetWidth(6)
	Style.Fill(thumb, "ARTWORK", 0, C.thumb):SetAllPoints()
	list.thumb = thumb
	list.offset = 0
	function list:Draw()
		local over = math.max(#self.things - count, 0)
		self.offset = math.max(0, math.min(self.offset, over))
		for i, row in ipairs(self.rows) do
			local thing = self.things[i + self.offset]
			row.thing = thing
			row:SetShown(thing ~= nil)
			if thing then
				fill(row, thing, i + self.offset)
			end
		end
		thumb:SetShown(over > 0)
		if over > 0 then
			local room = height - 4
			local size = math.max(room * count / #self.things, 24)
			thumb:SetHeight(size)
			thumb:ClearAllPoints()
			thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", -3, -2 - (room - size) * self.offset / over)
			self.perUnit = over / math.max(room - size, 1)
		end
	end
	function list:Show_(things)
		self.things = things
		self:Draw()
	end
	-- Scrolls just enough to bring something into sight.
	function list:Reveal(thing)
		for i, t in ipairs(self.things) do
			if t == thing then
				if i <= self.offset then
					self.offset = i - 1
				elseif i > self.offset + count then
					self.offset = i - count
				end
				return self:Draw()
			end
		end
	end
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", function(self, delta)
		self.offset = self.offset - delta * 3
		self:Draw()
	end)
	thumb:SetScript("OnMouseDown", function(self)
		local _, y = GetCursorPosition()
		self.from, self.start = y / self:GetEffectiveScale(), list.offset
	end)
	thumb:SetScript("OnMouseUp", function(self)
		self.from = nil
	end)
	thumb:SetScript("OnHide", function(self)
		self.from = nil
	end)
	thumb:SetScript("OnUpdate", function(self)
		if self.from then
			local _, y = GetCursorPosition()
			local to = math.floor(self.start + (self.from - y / self:GetEffectiveScale()) * (list.perUnit or 0) + 0.5)
			if to ~= list.offset then
				list.offset = to
				list:Draw()
			end
		end
	end)
	return list
end

local function Icon(parent, size, x)
	local t = parent:CreateTexture(nil, "ARTWORK")
	t:SetSize(size, size)
	t:SetPoint("LEFT", parent, "LEFT", x, 0)
	t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	return t
end

----------------------------------------------------------------------------
-- Left: the recipes
----------------------------------------------------------------------------
local OLD = 90 * 60 -- the site reads prices every hour, and a reload brings them here
local SHOWS = { { "known", "Known", 64 }, { "missing", "Not learned", 90 }, { "all", "All", 44 }, { "best", "Best crafts", 110 } }

local function Options()
	best = ns.db.show == "best" and Money.Best() or nil
	return {
		best = best,
		offer = Money.HasBest() or false,
		search = win.search:GetText(),
		show = (best or ns.db.show ~= "best") and ns.db.show or "known",
		canMake = ns.db.canMake,
		skillUps = ns.db.skillUps,
		from = ns.db.from,
		skill = ns.db.skill,
		sort = ns.db.sort or "type",
		folded = ns.db.folded and ns.db.folded[Data.prof],
	}
end

local function DrawRecipes()
	local opts = Options()
	local rows, n = Data.Rows(opts)
	for _, tab in ipairs(best and win.tabs or {}) do
		local more = tab:IsShown() and best.others[tab.prof]
		if more then
			rows[#rows + 1] = { tab = tab, head = tab.name, n = more .. " more" }
		end
	end
	win.recipes:Show_(rows)
	win.none:SetText(#rows > 0 and "" or #Data.list == 0 and "Reading your recipes..."
		or best and #best.list == 0 and "Nothing worth crafting right now." or "No recipes match.")
	local x = PAD
	for i, b in ipairs(win.shows) do
		b:Look(b.key == opts.show and "on" or nil, b.words, true)
		b:SetWidth(opts.offer and SHOWS[i][3] or 104)
		b:SetPoint("TOPLEFT", x, -(TOP + 32))
		b:SetShown(b.key ~= "best" or opts.offer)
		x = x + b:GetWidth() + 4
	end
	local old = best and best.at and time() - best.at > OLD
	win.source:SetText(not best and "" or not best.site and "Using " .. (Money.Ready() or "your price addon") .. "'s prices"
		or old and "Your site's prices, " .. math.floor((time() - best.at) / 3600 + 0.5) .. " hours old"
		or "Your site's prices" .. (best.at and " from " .. date("%H:%M", best.at) or ""))
	local tone = old and C.amber or C.muted
	win.source:SetTextColor(tone[1], tone[2], tone[3])
	win.reload:SetShown(old and true or false)
	win.sort:SetShown(not best)
	if best then
		win.sorts:Hide()
	end
	win.canMake:SetChecked(opts.canMake and true or false)
	win.skillUps:SetChecked(opts.skillUps and true or false)
	local missing = opts.show == "missing"
	win.sort:SetText("Sort: " .. (missing and opts.sort == "skill-up" and "type" or opts.sort))
	win.canMake:SetShown(not missing and not best)
	win.skillUps:SetShown(not missing and not best)
	win.skill:SetShown(missing)
	win.skill:SetChecked(opts.skill and true or false)
	win.from:SetShown(missing)
	win.from:Look(opts.from and "on" or nil, opts.from and KIND[opts.from] or "Any source", true)
	if not missing then
		win.menu:Hide()
	end
end

-- One, or as many as the site says are worth making.
local function StartCount()
	local e = picked and best and best.by[picked.id]
	win.count:SetText(tostring(e and tonumber(e.units) or 1))
end

local function Pick(r)
	picked = r
	if r then
		lastPicked[Data.prof] = r.id
	end
	StartCount()
	ns.Refresh()
end

-- How well it sells, in words.
local function Selling(e)
	local words = {}
	if e.sellThrough then
		words[1] = ("%d%% of listings sell"):format(e.sellThrough)
	end
	if e.perDay then
		words[#words + 1] = ("about %d a day"):format(e.perDay)
	end
	return table.concat(words, ", ")
end

local function MakeRecipeRow(row)
	row.on = Style.Fill(row, "BACKGROUND", 0, C.on)
	row.on:SetAllPoints()
	row.icon = Icon(row, 18, 6)
	row.can = Style.Text(row, Style.SMALL, C.muted)
	row.can:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	row.name = Style.Text(row, Style.BODY)
	row.name:SetJustifyH("LEFT")
	row:SetScript("OnClick", function(self)
		local t = self.thing
		if t.tab then
			OpenTab(t.tab)
		elseif t.head then
			ns.db.folded = ns.db.folded or {}
			ns.db.folded[Data.prof] = ns.db.folded[Data.prof] or {}
			ns.db.folded[Data.prof][t.head] = not ns.db.folded[Data.prof][t.head] or nil
			DrawRecipes()
		elseif not LinkClick(RecipeLink(t)) then
			Pick(t)
		end
	end)
	row:SetScript("OnDoubleClick", function(self)
		if self.thing.id then
			ShowQueue()
			Queue.Add(self.thing, 1)
		end
	end)
	row:SetScript("OnEnter", function(self)
		local t = self.thing
		local out = t and t.id and Data.Recipe(t.id).out
		if out then
			ItemTip(self, out)
			local e = best and best.by[t.id]
			if e and e.postAt then
				GameTooltip:AddLine(("Post at %s, profit about %s"):format(Money.Text(e.postAt), Money.Text(e.profit)), 1, 0.82, 0)
				if Selling(e) ~= "" then
					GameTooltip:AddLine(Selling(e), 1, 1, 1)
				end
				if e.note then
					GameTooltip:AddLine(e.note, 1, 1, 1, true)
				end
				GameTooltip:Show()
			end
		elseif t and t.id then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetSpellByID(t.id)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function FillRecipeRow(row, t)
	row.name:ClearAllPoints()
	row.name:SetPoint("RIGHT", row.can, "LEFT", -6, 0)
	row.icon:SetShown(t.head == nil)
	row.on:SetShown(t.head == nil and t == picked)
	if t.head then
		row.name:SetPoint("LEFT", row, "LEFT", 8, 0)
		row.name:SetText((t.tab and "" or t.folded and "+ " or "- ") .. t.head)
		local a = Style.Accent()
		row.name:SetTextColor(a[1], a[2], a[3])
		row.can:SetText(t.n)
		return
	end
	row.icon:SetTexture(t.icon)
	row.icon:SetDesaturated(not t.learned)
	row.icon:SetAlpha(t.learned and 1 or 0.5)
	row.name:SetPoint("LEFT", row, "LEFT", 30, 0)
	row.name:SetText(t.name)
	local need = not t.learned and Data.From(t.id)
	local c = t.learned and COLORS[t.color] or need.skill <= (Data.level or 0) and C.text or C.muted
	row.name:SetTextColor(c[1], c[2], c[3])
	if best then
		return row.can:SetText(Money.Text(best.by[t.id].profit))
	end
	local n = t.learned and Data.Craftable(t.id) or 0
	local sort = ns.db.sort
	if sort == "profit" or sort == "skill-up" and t.learned then
		local v
		if sort == "profit" then
			v = Money.Profit(t.id)
		else
			v = Money.SkillUp(t)
		end
		row.can:SetText(v and Money.Text(v) or "No price")
		return
	end
	row.can:SetText(need and (KIND[need.kind or "?"]) or n > 0 and tostring(n) or "")
end

----------------------------------------------------------------------------
-- Middle: the picked recipe
----------------------------------------------------------------------------
local REAGENTS = 8

local function MakeReagent(i)
	local row = CreateFrame("Button", nil, win)
	row:SetSize(MID_W - 24, 32)
	row:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 12, -(TOP + 148 + (i - 1) * 32))
	local glow = row:CreateTexture(nil, "HIGHLIGHT")
	glow:SetAllPoints()
	glow:SetColorTexture(1, 1, 1, 0.06)
	row.icon = Icon(row, 24, 2)
	row.have = Style.Text(row, Style.BODY)
	row.have:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	row.name = Style.Text(row, Style.BODY)
	row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -2)
	row.name:SetPoint("RIGHT", row.have, "LEFT", -8, 0)
	row.name:SetJustifyH("LEFT")
	row.sub = Style.Text(row, Style.SMALL, C.muted)
	row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", 34, -18)
	row.sub:SetJustifyH("LEFT")
	row:SetScript("OnClick", function(self)
		local _, link = C_Item.GetItemInfo(self.slot.id)
		if LinkClick(link) then
			return
		end
		local r = Data.byId[Data.makes[self.slot.id] or 0]
		if r then
			Pick(r)
			win.recipes:Reveal(r)
		end
	end)
	row:SetScript("OnEnter", function(self)
		ItemTip(self, self.slot.id)
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	return row
end

local function MapName(place)
	if type(place) ~= "number" then
		return place
	end
	local info = C_Map.GetMapInfo(place)
	return info and info.name
end

-- Two lines about one place to get a recipe.
local function Describe(src, profName)
	local kind, who, place, x, y, note = src[1], src[2], MapName(src[3]), src[4], src[5], src[6]
	local top, under = KIND[kind] .. (who and (": " .. who) or ""), {}
	if kind == "T" and not who then
		top = (note and "A " or "Any ") .. (profName or Data.profName or "profession") .. " trainer"
	elseif kind == "A" then
		top, place = "Auction house", "This recipe can be traded"
	elseif kind == "W" then
		place = not note and "A rare drop from enemies around the world" or nil
	elseif kind == "D" and who == "Bosses" then
		top = "Dungeon bosses"
	elseif kind == "D" then
		top, place = "Dungeon: " .. (place or "unknown"), who
	elseif kind == "M" then
		top = "Drops from " .. who
	elseif kind == "C" then
		top = who
	end
	if place and x and kind ~= "D" then
		place = ("%s %.0f, %.0f"):format(place, x, y)
	end
	under[#under + 1] = place
	under[#under + 1] = note
	if src[7] and src[7] ~= (UnitFactionGroup("player") == "Alliance" and "A" or "H") then
		under[#under + 1] = KIND[src[7] .. " only"]
	end
	return top, table.concat(under, ", ")
end

-- Marks a place on the game's map, with its arrow.
local function Pin(src)
	local spot = Data.Spots(src)[1]
	if not spot then
		return
	end
	local map, x, y, door = spot[1], spot[2], spot[3], spot[4]
	local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, map)
	if not ok or not can then
		return Queue.Say("The game can't mark " .. (MapName(map) or "that map") .. ".")
	end
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end
	Queue.Say("Marked on your map: " .. (door and "the way into " .. door or src[2] or "it") .. ", " .. (MapName(map) or "") .. ".")
end

ns.Pin, ns.Describe = Pin, Describe

local PLACES = 8
local function MakePlace()
	local row = CreateFrame("Button", nil, win)
	row:SetSize(MID_W - 24, 36)
	local glow = row:CreateTexture(nil, "HIGHLIGHT")
	glow:SetAllPoints()
	glow:SetColorTexture(1, 1, 1, 0.06)
	row.map = Style.Link(row, "Map")
	row.map:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.top = Style.Text(row, Style.BODY)
	row.top:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -3)
	row.top:SetWidth(MID_W - 24 - 44)
	row.top:SetJustifyH("LEFT")
	row.under = Style.Text(row, Style.SMALL, C.muted)
	row.under:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -20)
	row.under:SetJustifyH("LEFT")
	row.under:SetWordWrap(true)
	local function Go()
		Pin(row.src)
	end
	row:SetScript("OnClick", Go)
	row.map:SetScript("OnClick", Go)
	row:SetScript("OnEnter", function(self)
		local top, under = Describe(self.src)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(top, 1, 1, 1, true)
		GameTooltip:AddLine(under, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	return row
end

-- Under the materials of a recipe you haven't learned.
local function DrawPlaces(r, slots, money)
	local from = r and not r.learned and Data.From(r.id)
	local y = TOP + 148 + slots * 32 + 16
	win.whereHead:SetShown(from and true or false)
	win.whereHead:ClearAllPoints()
	win.whereHead:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 12, -y)
	win.toRoute:SetShown(from and Route and #from.list > 0 or false)
	win.recipeItem:SetShown(from and from.item ~= nil or false)
	win.recipeItem:ClearAllPoints()
	win.recipeItem:SetPoint("TOPRIGHT", win, "TOPLEFT", MID_X + MID_W - 12 - (win.toRoute:IsShown() and 112 or 0), -(y - 5))
	if from and Route then
		local on = Route.Has(r.id)
		win.toRoute:Look(not on and "quiet" or nil, on and "Take off route" or "Add to route", true)
		win.toRoute:ClearAllPoints()
		win.toRoute:SetPoint("TOPRIGHT", win, "TOPLEFT", MID_X + MID_W - 12, -(y - 7))
	end
	local list = from and from.list or {}
	local at, bottom, room = y + 20, H - PAD - 8 - 20 - (money > 0 and money + 8 or 0), PLACES
	for i, row in ipairs(win.places) do
		local src = i <= room and list[i] or nil
		if src then
			local top, under = Describe(src)
			local map = Data.Spots(src)[1] ~= nil
			local width = MID_W - 24 - (map and 44 or 4)
			row.top:SetWidth(width)
			row.top:SetText(top)
			row.under:SetWidth(width)
			row.under:SetText(under)
			row.map:SetShown(map)
			local tall = row.under:GetStringWidth() > width and 50 or 36 -- a long note takes a second line
			if at + tall > bottom then
				room, src = i - 1, nil
			else
				row:SetHeight(tall)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 12, -at)
				at = at + tall
			end
		end
		row.src = src
		row:SetShown(src ~= nil)
	end
	win.morePlaces:SetText(
		not from and "" or not ns.Sources and "Restart the game to load this list."
			or #list == 0 and "No known source yet."
			or #list > room and ("And %d more places."):format(#list - room) or ""
	)
	win.morePlaces:ClearAllPoints()
	win.morePlaces:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 14, -(at + 2))
end

local function Requirements(id)
	local ok, list = pcall(C_TradeSkillUI.GetRecipeRequirements, id)
	local words = {}
	for _, req in ipairs(ok and list or {}) do
		words[#words + 1] = req.met and req.name or ("|cffff7366" .. req.name .. " (not here)|r")
	end
	return #words > 0 and "Needs " .. table.concat(words, ", ") or ""
end

local function Cooldown(id)
	local ok, left = pcall(C_TradeSkillUI.GetRecipeCooldown, id)
	left = ok and tonumber(left) or 0
	if left <= 0 then
		return
	end
	return "Ready in " .. (SecondsToTime and SecondsToTime(left) or math.ceil(left / 3600) .. " hours")
end

-- What making it once costs, what it brings, and the difference. Under everything else in the middle.
local WHY = { bound = "Binds to you", price = "No price yet", loading = "..." }
local function DrawMoney(r)
	local rows = {}
	local e = r and best and best.by[r.id]
	if e and e.postAt and e.cost then -- the site's own figures, so they agree with its list
		rows = {
			{ "Materials", Money.Text(e.cost) },
			{ (e.makes or 1) > 1 and "Post each at" or "Post it at", Money.Text(e.postAt) },
			{ "Profit, after 5% cut", Money.Text(e.profit), COLORS[2] },
		}
		if e.sellThrough then
			rows[4] = { "Listings that sell", ("%d%%"):format(e.sellThrough) }
		end
	elseif r and not Money.missing and (Money.Ready() or Money.Cost(r.id)) then
		local cost, without = Money.Cost(r.id)
		rows[1] = { "Materials", cost and Money.Text(cost) or "No price for " .. (without and Data.ItemName(without) or "them") }
		local brings, how = Money.Brings(r.id)
		if brings then
			rows[2] = { how == "ah" and "Sells for, after 5% cut" or "A vendor pays", Money.Text(brings) }
			if cost then
				rows[3] = { brings >= cost and "Profit" or "Loss", Money.Text(math.abs(brings - cost)), brings >= cost and COLORS[2] or C.bad }
			end
		elseif WHY[how] then
			rows[2] = { "Sells for", WHY[how] }
		end
		local up = Money.SkillUp(r)
		if up then
			rows[#rows + 1] = { "Cost per skill-up", Money.Text(up) }
		end
	end
	local base = r and r.learned and TOP + 470 or H - PAD - 8
	for i, line in ipairs(win.money) do
		local row = rows[i]
		line.what:SetText(row and row[1] or "")
		line.sum:SetText(row and row[2] or "")
		local c = row and row[3] or C.text
		line.sum:SetTextColor(c[1], c[2], c[3])
		local y = base - (#rows - i + 1) * 16
		line.what:ClearAllPoints()
		line.what:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 12, -y)
		line.sum:ClearAllPoints()
		line.sum:SetPoint("TOPRIGHT", win, "TOPLEFT", MID_X + MID_W - 16, -y)
	end
	return #rows * 16
end

-- Your items the picked enchant can go on, over its materials.
local function MakeItemRow(row)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(24, 24)
	row.icon:SetPoint("LEFT", 6, 0)
	row.where = Style.Text(row, Style.SMALL, C.muted)
	row.where:SetPoint("RIGHT", -8, 0)
	row.name = Style.Text(row, Style.BODY)
	row.name:SetPoint("LEFT", 38, 0)
	row.name:SetPoint("RIGHT", row.where, "LEFT", -8, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	row:SetScript("OnClick", function(self)
		Queue.Enchant(picked, self.thing) -- before touching the window, or the game blocks it
		win.items:Hide()
	end)
	row:SetScript("OnEnter", function(self) -- shows an enchant that's already on it
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByGUID(self.thing.guid)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
end
local function FillItemRow(row, item)
	row.icon:SetTexture(item.icon)
	row.name:SetText(item.name)
	local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
	row.name:SetTextColor(c and c.r or C.text[1], c and c.g or C.text[2], c and c.b or C.text[3])
	row.where:SetText(item.worn and "worn" or "in bags")
end
local function MakeItems(low)
	local top = TOP + 120
	local f = CreateFrame("Frame", nil, win)
	f:SetFrameStrata("HIGH")
	f:EnableMouse(true)
	f:SetSize(MID_W - 16, low - 6 - top)
	f:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 8, -top)
	Style.Pop(f)
	f.title = Style.Text(f, Style.BODY)
	f.title:SetPoint("TOPLEFT", 10, -10)
	f.title:SetText("Pick an item")
	f.done = Style.Link(f, "Close")
	f.done:SetPoint("TOPRIGHT", -4, -6)
	f.done:SetScript("OnClick", function() f:Hide() end)
	f.list = List(f, MID_W - 32, 32 * 9 + 20, 32, MakeItemRow, FillItemRow)
	f.list:SetPoint("TOPLEFT", 8, -32)
	f.other = Style.NewButton(f, "Click an item in the game instead", MID_W - 32, 32)
	f.other:SetPoint("BOTTOMLEFT", 8, 8)
	Tip(f.other, "Click an item in the game", "In your bags, on your character or in a trade.")
	f.other:SetScript("OnClick", function()
		Queue.Enchant(picked)
		f:Hide()
	end)
	f:Hide()
	return f
end
local function OnEnchantClick()
	if win.items:IsShown() then
		return win.items:Hide()
	end
	local items = not Queue.TradeItem() and Data.Targets(picked.id) or {}
	if #items == 0 then -- theirs, or the game's own way: a click on the item
		return Queue.Enchant(picked)
	end
	win.items.recipe, win.items.list.offset = picked.id, 0
	win.items.list:Show_(items)
	win.items:Show()
end

local function DrawPicked()
	local r = picked
	local f = r and Data.Recipe(r.id)
	win.icon:SetShown(r ~= nil)
	win.name:SetText(r and r.name or "Pick a recipe.")
	win.matsHead:SetShown(r ~= nil)
	local queueable = r and Data.Queueable(r.id)
	local lines, lacking = {}, false
	if r then
		win.icon:SetTexture(r.icon)
		if f.made > 1 then
			lines[#lines + 1] = "Makes " .. f.made
		end
		if r.learned then
			lines[#lines + 1] = CHANCE[r.color]
			if r.grey and r.color < 3 then
				lines[#lines] = lines[#lines] .. ", grey at " .. r.grey
			end
		else
			local need = Data.From(r.id).skill
			lines[#lines + 1] = "Not learned"
			if need > 0 then
				lines[#lines + 1] = ("Needs %s %d, you have %d"):format(Data.profName or "skill", need, Data.level or 0)
				lacking = need > (Data.level or 0)
			end
		end
	end
	local e = r and best and best.by[r.id]
	local wait = r and Cooldown(r.id)
	if e and e.units then
		lines = { wait or e.units == 1 and "Worth making one now" or ("Worth making about %d now"):format(e.units) }
	end
	win.info:SetText(table.concat(lines, ". "))
	local tone = lacking and C.amber or C.muted
	win.info:SetTextColor(tone[1], tone[2], tone[3])
	DrawPlaces(r, f and math.min(#f.slots, REAGENTS) or 0, DrawMoney(r))
	win.needs:SetText(e and e.note or wait or r and Requirements(r.id) or "") -- a note can take two lines
	for i, row in ipairs(win.reagents) do
		local slot = f and f.slots[i]
		row.slot = slot
		row:SetShown(slot ~= nil)
		if slot then
			local have, bank = Data.InBags(slot), Data.InBank(slot)
			row.icon:SetTexture(C_Item.GetItemIconByID(slot.id))
			row.name:SetText(Data.ItemName(slot.id) or "...")
			row.have:SetText(have .. " / " .. slot.need)
			local c = have >= slot.need and C.text or C.bad
			row.have:SetTextColor(c[1], c[2], c[3])
			local sub = {}
			if bank > 0 then
				sub[#sub + 1] = bank .. " in the bank"
			end
			if Data.makes[slot.id] then
				sub[#sub + 1] = "you can make this"
			end
			local each, how = Money.Each(slot.id)
			if each then
				sub[#sub + 1] = Money.Text(each) .. (how == "vendor" and " at a vendor" or " each")
			end
			row.sub:SetText(table.concat(sub, ", "))
			row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 34, #sub > 0 and -2 or -9)
		end
	end
	local add = r ~= nil and r.learned and queueable or false
	local can = add and Queue.Spare(r.id) or 0
	local queued = add and Queue.Queued(r.id) or 0
	for _, part in ipairs({ win.count, win.less, win.more, win.add, win.addAll }) do
		part:SetShown(add)
	end
	win.add:Look("quiet", "Add to queue", add)
	win.addAll:Look(nil, can > 0 and "Add all (" .. can .. ")" or queued > 0 and "Queued (" .. queued .. ")" or "Add all", can > 0)
	local enchant = r ~= nil and r.learned and Data.IsEnchant(r.id) or false
	win.enchant:SetShown(enchant)
	if enchant then
		local can = Data.Craftable(r.id) > 0
		if win.items:IsShown() then
			local items = can and win.items.recipe == r.id and not Queue.TradeItem() and Data.Targets(r.id) or {}
			win.items.list:Show_(items)
			win.items:SetShown(#items > 0)
		end
		win.enchant:Look("quiet", Queue.TradeItem() and "Enchant their item" or "Enchant an item", can)
	else
		win.items:Hide()
	end
	win.game:SetShown(r ~= nil and r.learned and not queueable and not enchant)
end

----------------------------------------------------------------------------
-- Right: the queue
----------------------------------------------------------------------------
local can, short = {}, {}

local function MakeQueueRow(row)
	row.on = Style.Fill(row, "BACKGROUND", 0, C.on)
	row.on:SetAllPoints()
	row.icon = Icon(row, 24, 6)
	row.x = Style.Link(row, "Remove")
	row.x:SetPoint("RIGHT", row, "RIGHT", -2, 0)
	row.up = Style.Link(row, "Up")
	row.up:SetPoint("RIGHT", row.x, "LEFT", 0, 0)
	row.name = Style.Text(row, Style.BODY)
	row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 38, -4)
	row.name:SetPoint("RIGHT", row.up, "LEFT", -4, 0)
	row.name:SetJustifyH("LEFT")
	row.sub = Style.Text(row, Style.SMALL, C.muted)
	row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", 38, -20)
	row.sub:SetJustifyH("LEFT")
	row.x:SetScript("OnClick", function()
		Queue.Remove(row.thing)
	end)
	row.up:SetScript("OnClick", function()
		Queue.Up(row.thing)
	end)
	row:SetScript("OnClick", function(self)
		local r = Data.byId[self.thing.id]
		if r then
			Pick(r)
			win.recipes:Reveal(r)
		end
	end)
	row:SetScript("OnEnter", function(self)
		local out = Data.Recipe(self.thing.id).out
		if out then
			ItemTip(self, out)
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function FillQueueRow(row, e, i)
	local run = Queue.Running()
	local making = run ~= nil and run.entry == e
	row.on:SetShown(making)
	row.icon:SetTexture(e.icon)
	row.name:SetText(e.count .. " x " .. e.name)
	row.up:SetShown(i > 1)
	row.x:SetShown(not making)
	local text, c = "Ready", C.muted
	if making then
		text, c = "Making this", Style.Accent()
	elseif e.prof ~= Data.prof then
		text = "In " .. (e.profName or "another profession")
	elseif (can[e] or 0) < e.count then
		text, c = (can[e] or 0) == 0 and "No materials yet" or "Materials for " .. can[e], C.amber
	end
	row.sub:SetText(text)
	row.sub:SetTextColor(c[1], c[2], c[3])
end

local function MakeShortRow(row)
	row.n = Style.Text(row, Style.BODY)
	row.n:SetPoint("LEFT", row, "LEFT", 8, 0)
	row.add = Style.Link(row, "Queue it")
	row.add:SetPoint("RIGHT", row, "RIGHT", -2, 0)
	row.cost = Style.Text(row, Style.SMALL, C.muted)
	row.n:SetPoint("RIGHT", row.cost, "LEFT", -4, 0)
	row.n:SetJustifyH("LEFT")
	row.add:SetScript("OnClick", function()
		local t = row.thing
		local r = Data.byId[Data.makes[t.id] or 0]
		if r then
			ShowQueue()
			Queue.Add(r, math.ceil(t.n / Data.Recipe(r.id).made), true)
		end
	end)
	row:SetScript("OnEnter", function(self)
		ItemTip(self, self.thing.id)
		local each, how = Money.Each(self.thing.id)
		if each then
			GameTooltip:AddLine((how == "vendor" and "%s each at a vendor" or "About %s each at auction"):format(Money.Text(each)), 1, 0.82, 0)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

-- How many of what's still needed are waiting in the bank.
local function Banked(t)
	return math.min(Data.InBank({ ids = { t.id } }), t.n)
end

local function FillShortRow(row, t)
	row.n:SetText(t.n .. " " .. (Data.ItemName(t.id) or "..."))
	local made = Data.makes[t.id] ~= nil
	row.add:SetShown(made)
	local each = Money.Each(t.id)
	local bank = Banked(t)
	local buy = each and bank < t.n and Money.Text(each * (t.n - bank)) or nil
	row.cost:SetText(bank == t.n and "in your bank" or bank > 0 and bank .. " in bank" .. (buy and ", " .. buy or "") or buy or "")
	row.cost:ClearAllPoints()
	if made then
		row.cost:SetPoint("RIGHT", row.add, "LEFT", -4, 0)
	else
		row.cost:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	end
end

local function DrawQueue()
	local entries, run = Queue.List(), Queue.Running()
	can, short = Queue.Plan()
	win.queue:Show_(entries)
	win.empty:SetShown(#entries == 0)
	win.shortHead:SetText(#short > 0 and "STILL NEEDED" or "")
	win.short:SetShown(#short > 0)
	win.short:Show_(short)
	local buy = {}
	for _, t in ipairs(short) do
		local bank = Banked(t)
		if bank < t.n then
			buy[#buy + 1] = { id = t.id, n = t.n - bank }
		end
	end
	local sum, unknown = Money.Total(buy)
	win.share:SetShown(#short > 0)
	if #short == 0 and win.copy then
		win.copy:Hide()
	end
	win.total:SetText((sum or 0) > 0 and "About " .. Money.Text(sum) .. (unknown > 0 and (", %d without a price"):format(unknown) or " to buy") or "")
	win.status:SetText(Queue.status)
	local stops, routing = Route and #Route.List() or 0, win.stops and win.stops:IsShown() or false
	for _, tab in ipairs({ { win.toQueue, "Queue", #entries, not routing }, { win.route, "Route", stops, routing } }) do
		local b, name, n, on = tab[1], tab[2], tab[3], tab[4]
		b:Look(on and "on" or nil, n > 0 and ("%s (%d)"):format(name, n) or name, true)
		b.line:SetShown(on)
	end
	win.route:SetShown(Route ~= nil)
	win.queue:SetShown(not routing)
	win.clear:SetShown((routing and stops or #entries) > 0)
	if routing then
		ShowRoute()
	end
	if not ns.isOpen then
		local dead = UnitIsDeadOrGhost("player")
		win.status:SetText(dead and "You're dead." or "")
		win.go:Look(not dead and "go" or nil, dead and "Craft" or "Open " .. (Data.profName or "it"), not dead)
	elseif run then
		win.go:Look(nil, "Crafting", false)
	else
		win.go:Look(#entries > 0 and "go" or nil, Queue.Going() and "Craft next" or "Craft", #entries > 0)
	end
end

----------------------------------------------------------------------------
-- The window itself
----------------------------------------------------------------------------
-- Your professions, a click to open each.
function OpenTab(b)
	if b.prof == Data.prof and ns.isOpen then
		return
	elseif Queue.Running() then
		return Queue.Say("Stop crafting first.")
	end
	CastSpellByName(b.spell)
end

local function DrawTabs()
	local i = 0
	local known = { GetProfessions() }
	for slot = 1, 7 do -- with gaps for the professions you don't have
		local index = known[slot]
		local name, icon, spells, offset, line, _
		if index then
			name, icon, _, _, spells, offset, line = GetProfessionInfo(index)
		end
		local info = (spells or 0) > 0 and C_SpellBook.GetSpellBookItemInfo(offset + 1, Enum.SpellBookSpellBank.Player)
		local spell = info and info.spellID
		if spell and C_TradeSkillUI.CanTradeSkillShowCraftingUI(spell) then
			i = i + 1
			local b = win.tabs[i]
			if not b then
				b = CreateFrame("Button", nil, win)
				b:SetSize(36, 36)
				b:SetPoint("TOPLEFT", win, "TOPLEFT", PAD + (i - 1) * 44, -36)
				Style.Flat(b, C.button, C.edge)
				b.icon = b:CreateTexture(nil, "ARTWORK")
				b.icon:SetPoint("TOPLEFT", 2, -2)
				b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
				b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				b.line = Style.Fill(b, "OVERLAY", 0, Style.Accent())
				b.line:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
				b.line:SetSize(36, 2)
				b:SetScript("OnClick", function(self)
					OpenTab(self)
				end)
				win.tabs[i] = b
			end
			b.prof, b.spell, b.name = line, C_Spell.GetSpellName(spell) or name, name
			b.icon:SetTexture(icon)
			b.icon:SetAlpha(line == Data.prof and 1 or 0.6)
			b.line:SetShown(line == Data.prof)
			Tip(b, name)
			b:Show()
		end
	end
	for n = i + 1, #win.tabs do
		win.tabs[n]:Hide()
	end
	local level, most = Data.Skill()
	win.prof:ClearAllPoints()
	win.prof:SetPoint("LEFT", win, "TOPLEFT", PAD + i * 44 + 4, -54)
	win.prof:SetText((Data.profName or "") .. (level and ("  |cff94949e%d / %d|r"):format(level, most) or ""))
	win.links.items[2]:SetText("All of " .. (Data.profName or "it"))
end

function ns.Place()
	if not win then
		return
	end
	Style.Fit(win)
	Style.Rethin()
	local pos = ns.db.pos
	Style.Put(win, "TOPLEFT", UIParent, "TOPLEFT", pos and pos[1] or 40, pos and pos[2] or -110)
end

local function Resize(by)
	ns.db.size = math.max(70, math.min(Style.Size() + by, 150))
	ns.Place()
end

local function Text(parent, size, x, y, width, color)
	local fs = Style.Text(parent, size, color)
	fs:SetPoint("TOPLEFT", win, "TOPLEFT", x, -y)
	fs:SetWidth(width)
	fs:SetJustifyH("LEFT")
	return fs
end

local function Head(text, x, y)
	local fs = Style.Heading(win, text)
	fs:SetPoint("TOPLEFT", win, "TOPLEFT", x, -y)
	return fs
end

-- The shopping list, over the queue: as text to copy, or as what an auction addon's search box takes. The game can't put
-- anything on the clipboard itself, so the keys do it.
local function ShowList(way)
	local f = win.copy
	if not f then
		f = CreateFrame("Frame", nil, win)
		win.copy = f
		f:SetFrameStrata("HIGH")
		f:EnableMouse(true)
		f:SetSize(RIGHT_W, 40 * 7 + 4)
		f:SetPoint("TOPLEFT", win, "TOPLEFT", RIGHT_X, -TOP)
		f:SetClipsChildren(true)
		Style.Pop(f)
		f.done = Style.Link(f, "Close")
		f.done:SetPoint("TOPRIGHT", -4, -6)
		f.done:SetScript("OnClick", function() f:Hide() end)
		local ways = { { "list", "Text" } }
		if AuxForeverAPI or C_AddOns.IsAddOnLoaded("auxForever") then
			ways[#ways + 1] = { "aux", "aux" }
		end
		if TSM_API then
			ways[#ways + 1] = { "tsm", "TSM" }
		end
		if Queue.HasAuctionator() then
			ways[#ways + 1] = { "auctionator", "Auctionator" }
		end
		f.ways = {}
		local x = 10
		for i, w in ipairs(ways) do
			local width = w[1] == "auctionator" and 84 or 44
			local b = Style.GoButton(f, width, 22, Style.SMALL)
			b:SetPoint("TOPLEFT", x, -8)
			b:SetScript("OnClick", function() ShowList(w[1]) end)
			b.way, b.label = w[1], w[2]
			x = x + width + 4
			f.ways[i] = b
		end
		f.say = Style.Text(f, Style.SMALL, C.muted)
		f.say:SetPoint("TOPLEFT", 10, -36)
		f.say:SetWidth(RIGHT_W - 20)
		f.say:SetJustifyH("LEFT")
		f.say:SetWordWrap(true)
		f.box = Style.Input(f, RIGHT_W - 20, 40 * 7 - 78)
		f.box:SetMultiLine(true)
		f.box:SetTextInsets(8, 8, 8, 8)
		f.box:SetPoint("TOPLEFT", 10, -72)
		f.box:SetScript("OnEscapePressed", function() f:Hide() end)
		f.box:SetScript("OnTextChanged", function(self, typed) -- it's only there to be copied
			if typed then
				self:SetText(f.text)
				self:HighlightText()
			end
		end)
	end
	local sent = way == "auctionator"
	if sent then
		CraftQueue.SendToAuctionator()
	end
	local text, why = CraftQueue.NeedsText((way == "aux" or way == "tsm") and "search" or "list")
	f.text = text or ""
	for _, b in ipairs(f.ways) do
		b:Look(b.way == way and "on" or nil, b.label, true)
	end
	local keys = IsMacClient and IsMacClient() and "Cmd-C" or "Ctrl-C"
	f.say:SetText(not text and why or sent and Queue.status
		or way == "aux" and ("Press %s, paste in aux's search box."):format(keys)
		or way == "tsm" and ("Press %s, paste in TSM's search box."):format(keys)
		or ("Press %s to copy."):format(keys) .. (C_AddOns.IsAddOnLoaded("WowAhFeed") and " WowAhFeed already has it." or ""))
	f:Show()
	f.box:SetText(f.text)
	f.box:SetFocus()
	f.box:HighlightText()
end

-- The recipe route, over the queue.
local function MakeStopRow(row)
	row.icon = Icon(row, 24, 6)
	row.x = Style.Link(row, "Remove")
	row.x:SetPoint("RIGHT", row, "RIGHT", -2, 0)
	row.map = Style.Link(row, "Map")
	row.map:SetPoint("RIGHT", row.x, "LEFT", 0, 0)
	row.name = Style.Text(row, Style.BODY)
	row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 38, -4)
	row.name:SetPoint("RIGHT", row.map, "LEFT", -4, 0)
	row.name:SetJustifyH("LEFT")
	row.sub = Style.Text(row, Style.SMALL, C.muted)
	row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", 38, -20)
	row.sub:SetJustifyH("LEFT")
	row.x:SetScript("OnClick", function()
		Route.Remove(row.thing.entry.id)
	end)
	row.map:SetScript("OnClick", function()
		local src, to = row.thing.src, row.thing.to
		ns.Pin({ src[1], to[4] and "the way into " .. to[4] or src[1] == "A" and "the auction house" or src[2], to[1], to[2], to[3] })
	end)
	row:SetScript("OnEnter", function(self)
		local top, under = ns.Describe(self.thing.src, self.thing.entry.profName)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(self.thing.entry.name, 1, 1, 1, true)
		GameTooltip:AddLine(top, nil, nil, nil, true)
		if under ~= "" then
			GameTooltip:AddLine(under, nil, nil, nil, true)
		end
		for _, line in ipairs(Route.Way(win.stops.list.things, self.thing)) do
			GameTooltip:AddLine(line, 0.6, 0.8, 1, true)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
end
local function FillStopRow(row, stop)
	local src = stop.src
	local zone = type(src[3]) == "number" and C_Map.GetMapInfo(src[3])
	local city = src[1] == "A" and stop.to and C_Map.GetMapInfo(stop.to[1])
	row.icon:SetTexture(stop.entry.icon)
	row.name:SetText(stop.entry.name)
	row.sub:SetText(src[1] == "T" and not src[2] and "Any trainer" or src[1] == "A" and "Auction house" .. (city and ", " .. city.name or "")
		or zone and zone.name or type(src[3]) == "string" and src[3] or src[2] or "")
	row.map:SetShown(stop.to ~= nil and stop.to[2] ~= nil)
end

function ShowRoute()
	local f = win.stops
	if not f then
		f = CreateFrame("Frame", nil, win)
		win.stops = f
		f:SetSize(RIGHT_W, 40 * 7 + 4)
		f:SetPoint("TOPLEFT", win, "TOPLEFT", RIGHT_X, -TOP)
		f.list = List(f, RIGHT_W, 40 * 5 + 4, 40, MakeStopRow, FillStopRow)
		f.list:SetPoint("TOPLEFT", 0, 0)
		f.say = Style.Text(f, Style.SMALL, C.muted)
		f.say:SetPoint("TOPLEFT", f.list, "BOTTOMLEFT", 0, -12)
		f.empty = Style.Text(f.list, Style.BODY, C.muted)
		f.empty:SetPoint("TOPLEFT", 8, -12)
		f.empty:SetWidth(RIGHT_W - 24)
		f.empty:SetJustifyH("LEFT")
		f.empty:SetWordWrap(true)
		f.empty:SetText("Your route is empty.\n\nPick a recipe under Not learned, then click Add to route.")
		f.send = Style.GoButton(f, RIGHT_W, 32)
		f.send:SetPoint("BOTTOMLEFT", 0, 4)
		f.send:SetScript("OnClick", function() Route.Send() end)
		f.unsend = Style.NewButton(f, "Remove guide", 104, 32)
		f.unsend:SetPoint("BOTTOMRIGHT", 0, 4)
		f.unsend:SetScript("OnClick", function() Route.Unsend() end)
		Tip(f.unsend, "Remove guide", "From RestedXP. Your list stays.")
	end
	local has, n = Route.HasRestedXP(), #Route.List()
	f.say:SetText(n > 0 and "Nearest first." or "")
	f.empty:SetShown(n == 0)
	f.unsend:SetShown(Route.Sent())
	f.send:SetWidth(Route.Sent() and RIGHT_W - 104 - 4 or RIGHT_W)
	f.send:Look(has and n > 0 and "go" or nil, not has and "RestedXP isn't on" or n > 1 and ("Send all %d to RestedXP"):format(n) or "Send to RestedXP", has and n > 0)
	f.list:Show_(Route.Stops())
	if not f:IsShown() or not f.open then
		f.open = true
		f:Show()
		ns.Refresh() -- the tabs
	end
end

-- Back to the queue.
function ShowQueue()
	if win.stops and win.stops:IsShown() then
		win.stops:Hide()
		ns.Refresh()
	end
end

-- A list that opens under a button. choices are { key, words }; none is the words for no choice at all.
local function Menu(button, choices, none, pick, width)
	local menu = CreateFrame("Frame", nil, win)
	menu:SetFrameStrata("HIGH")
	menu:EnableMouse(true)
	menu:SetSize(width or 120, (#choices + (none and 1 or 0)) * 24 + 4)
	menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -2)
	Style.Pop(menu)
	menu:Hide()
	menu.items = {}
	local first = none and 0 or 1
	for i = first, #choices do
		local choice = choices[i]
		local b = Style.Link(menu, choice and choice[2] or none)
		b:SetSize((width or 120) - 4, 24)
		b:SetPoint("TOPLEFT", 2, -2 - (i - first) * 24)
		b:SetScript("OnClick", function()
			menu:Hide()
			pick(choice and choice[1] or nil)
		end)
		menu.items[i] = b
	end
	win.menus = win.menus or {}
	win.menus[#win.menus + 1] = menu
	button:SetScript("OnClick", function()
		for _, other in ipairs(win.menus) do
			if other ~= menu then
				other:Hide()
			end
		end
		menu:SetShown(not menu:IsShown())
	end)
	return menu
end

local function Build()
	Style.Wear(ns.db.look)
	win = Style.NewWindow("CraftQueueFrame", UIParent, "CraftQueue")
	win:Hide()
	win:SetSize(W, H)
	win:SetFrameStrata("MEDIUM")
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:SetMovable(true)
	win:EnableMouse(true)
	win.closeButton:SetScript("OnClick", function()
		ns.Close()
	end)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.db.pos = { self:GetLeft(), self:GetTop() - UIParent:GetHeight() * UIParent:GetEffectiveScale() / self:GetEffectiveScale() }
		ns.Place()
	end)

	-- The title bar
	local small = Style.Link(win, "-", Style.BODY)
	small:SetPoint("TOPLEFT", win, "TOPLEFT", Style.look == "forever" and 12 or 4, -3) -- clear of the game's border
	small:SetScript("OnClick", function() Resize(-5) end)
	Tip(small, "Smaller window")
	local big = Style.Link(win, "+", Style.BODY)
	big:SetPoint("LEFT", small, "RIGHT", 2, 0)
	big:SetScript("OnClick", function() Resize(5) end)
	Tip(big, "Bigger window")
	local theirs = Style.Link(win, "Blizzard's window")
	theirs:SetPoint("TOPRIGHT", win, "TOPRIGHT", -28, -3)
	theirs:SetScript("OnClick", function() ns.UseGame(true, picked and picked.learned and picked.id) end)
	Tip(theirs, "Use Blizzard's window", "The CraftQueue button above it brings you back.")

	win.look = Style.Link(win, "Look")
	win.look:SetPoint("RIGHT", theirs, "LEFT", -8, 0)
	local looks = {}
	for _, l in ipairs(Style.LOOKS) do
		if l[1] ~= "ellesmere" or Style.HasEllesmere() then
			looks[#looks + 1] = { l[1], l[2] }
		end
	end
	win.looks = Menu(win.look, looks, nil, ns.SetLook)
	for i, l in ipairs(looks) do -- the one you have
		if l[1] == Style.look then
			local on = Style.Fill(win.looks.items[i], "BACKGROUND", 0, C.on)
			on:SetAllPoints()
		end
	end
	Tip(win.look, "Change the look", "WoW Forever, Modern or EllesmereUI.")
	for _, b in ipairs({ small, big, theirs, win.look }) do
		Style.OnTitle(b)
	end

	win.tabs = {}
	win.prof = Style.Text(win, Style.BIG, C.white)
	win.link = Style.GoButton(win, 104, 24, Style.SMALL)
	win.link:SetPoint("LEFT", win.prof, "RIGHT", 12, 0)
	win.link:Look(nil, "Link in chat", true)
	win.links = Menu(win.link, { { "recipe", "The picked recipe" }, { "prof", "All of it" } }, nil, LinkInChat, 176)
	Tip(win.link, "Link in chat", "Links to one recipe work. Links to a whole profession often don't open for others.")
	if C_AddOns.IsAddOnLoaded("Skillet") then
		win.link:Hide() -- no room beside this
		local b = Style.GoButton(win, 200, 24, Style.SMALL)
		b:SetPoint("TOPRIGHT", win, "TOPRIGHT", -PAD, -33)
		b:Look(nil, "Turn Skillet off and reload", true)
		b:SetScript("OnClick", function()
			C_AddOns.DisableAddOn("Skillet")
			ReloadUI()
		end)
		local t = Style.Text(win, Style.SMALL, C.amber)
		t:SetPoint("RIGHT", b, "LEFT", -8, 0)
		t:SetText("Skillet is on too, so both windows open.")
	end

	-- Left
	win.search = Style.Input(win, LEFT_W, 24)
	win.search:SetPoint("TOPLEFT", PAD, -TOP)
	local hint = Style.Text(win.search, Style.BODY, C.muted)
	hint:SetPoint("LEFT", 8, 0)
	hint:SetText("Search recipes or materials")
	win.search:SetScript("OnTextChanged", function(self)
		hint:SetShown((self:GetText() or "") == "")
		win.recipes.offset = 0
		DrawRecipes()
	end)
	win.shows = {}
	for i, s in ipairs(SHOWS) do -- DrawRecipes puts them in place
		local b = Style.GoButton(win, s[3], 24, Style.SMALL)
		b.key, b.words = s[1], s[2]
		b:SetScript("OnClick", function(self)
			ns.db.show = self.key
			win.recipes.offset = 0
			DrawRecipes()
			if best and best.list[1] and not (picked and best.by[picked.id]) then
				return Pick(best.list[1])
			end
			StartCount()
			ns.Refresh()
		end)
		win.shows[i] = b
	end
	Tip(win.shows[4], "Best crafts", "Most profit first.")
	win.source = Style.Text(win, Style.SMALL, C.muted)
	win.source:SetPoint("TOPLEFT", PAD, -(TOP + 72))
	win.reload = Style.Link(win, "Reload")
	win.reload:SetPoint("TOPRIGHT", win, "TOPLEFT", PAD + LEFT_W, -(TOP + 66))
	win.reload:SetScript("OnClick", function() ReloadUI() end)
	Tip(win.reload, "Get the newest prices", "Reloads your addons.")
	win.canMake = Style.Check(win, "Can make", function(on)
		ns.db.canMake = on or nil
		DrawRecipes()
	end)
	win.canMake:SetPoint("TOPLEFT", PAD, -(TOP + 68))
	win.skillUps = Style.Check(win, "Skill-ups", function(on)
		ns.db.skillUps = on or nil
		DrawRecipes()
	end)
	win.skillUps:SetPoint("TOPLEFT", PAD + 108, -(TOP + 68))
	-- In their place for recipes you haven't learned
	win.skill = Style.Check(win, "Can learn now", function(on)
		ns.db.skill = on or nil
		win.recipes.offset = 0
		DrawRecipes()
	end)
	win.skill:SetPoint("TOPLEFT", PAD, -(TOP + 68))
	win.from = Style.GoButton(win, 96, 24, Style.SMALL)
	win.from:SetPoint("TOPLEFT", PAD + 132, -(TOP + 66))
	win.menu = Menu(win.from, KINDS, "Any source", function(kind)
		ns.db.from = kind
		win.recipes.offset = 0
		DrawRecipes()
	end)
	Tip(win.from, "Where it comes from", "Show one source only.")
	win.sort = Style.Link(win, "Sort: name")
	win.sort:SetWidth(88)
	win.sort:SetPoint("TOPRIGHT", win, "TOPLEFT", PAD + LEFT_W, -(TOP + 66))
	win.sorts = Menu(win.sort, SORTS, nil, function(sort)
		ns.db.sort = sort
		win.recipes.offset = 0
		DrawRecipes()
	end)
	Tip(win.sort, "Change the order", "Profit and Cheapest skill-up show amounts.")
	win.recipes = List(win, LEFT_W, H - TOP - 96 - PAD, 24, MakeRecipeRow, FillRecipeRow)
	win.recipes:SetPoint("TOPLEFT", PAD, -(TOP + 96))
	win.none = Style.Text(win.recipes, Style.BODY, C.muted)
	win.none:SetPoint("TOP", 0, -24)

	-- Middle
	local panel = CreateFrame("Frame", nil, win)
	panel:SetSize(MID_W, H - TOP - PAD)
	panel:SetPoint("TOPLEFT", MID_X, -TOP)
	Style.Inset(panel)
	local art = CreateFrame("Button", nil, win)
	art:SetSize(40, 40)
	art:SetPoint("TOPLEFT", MID_X + 12, -(TOP + 12))
	win.icon = art:CreateTexture(nil, "ARTWORK")
	win.icon:SetAllPoints()
	win.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	art:SetScript("OnEnter", function(self)
		local out = picked and Data.Recipe(picked.id).out
		if out then
			ItemTip(self, out)
		elseif picked then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetSpellByID(picked.id)
			GameTooltip:Show()
		end
	end)
	art:SetScript("OnLeave", GameTooltip_Hide)
	art:SetScript("OnClick", function()
		LinkClick(RecipeLink(picked))
	end)
	win.name = Text(art, Style.BIG, MID_X + 64, TOP + 12, MID_W - 76, C.white)
	win.name:SetHeight(40)
	win.name:SetJustifyV("MIDDLE")
	win.name:SetWordWrap(true)
	win.info = Text(art, Style.SMALL, MID_X + 12, TOP + 64, MID_W - 24, C.muted)
	win.needs = Text(art, Style.SMALL, MID_X + 12, TOP + 82, MID_W - 24, C.muted)
	win.needs:SetHeight(28)
	win.needs:SetJustifyV("TOP")
	win.needs:SetWordWrap(true)
	win.matsHead = Style.Heading(art, "MATERIALS")
	win.matsHead:SetPoint("TOPLEFT", win, "TOPLEFT", MID_X + 12, -(TOP + 124))
	win.reagents = {}
	for i = 1, REAGENTS do
		win.reagents[i] = MakeReagent(i)
	end
	win.money = {}
	for i = 1, 4 do
		local line = { what = Style.Text(art, Style.SMALL, C.muted), sum = Style.Text(art, Style.SMALL) }
		line.sum:SetJustifyH("RIGHT")
		win.money[i] = line
	end
	win.whereHead = Style.Heading(art, "WHERE TO GET IT")
	win.recipeItem = Style.Link(win, "Recipe")
	win.recipeItem:SetScript("OnEnter", function(self)
		ItemTip(self, Data.From(picked.id).item)
	end)
	win.recipeItem:SetScript("OnLeave", GameTooltip_Hide)
	win.recipeItem:SetScript("OnClick", function()
		local _, link = C_Item.GetItemInfo(Data.From(picked.id).item)
		LinkClick(link)
	end)
	win.toRoute = Style.GoButton(win, 104, 24, Style.SMALL)
	win.toRoute:SetScript("OnClick", function()
		if Route.Has(picked.id) then
			Route.Remove(picked.id)
		elseif Route.Add(picked) then
			ShowRoute() -- so it's plain that it went somewhere, and that more can follow
		end
	end)
	Tip(win.toRoute, "Your recipe route", "A trip to get your recipes, nearest first. Can go to RestedXP.")
	win.places = {}
	for i = 1, PLACES do
		win.places[i] = MakePlace()
	end
	win.morePlaces = Style.Text(art, Style.SMALL, C.muted)
	local low = H - PAD - 12 - 32
	win.less = Style.NewButton(win, "-", 32, 32)
	win.less:SetPoint("TOPLEFT", MID_X + 12, -(low - 40))
	win.count = Style.Input(win, 64, 32)
	win.count:SetPoint("TOPLEFT", MID_X + 48, -(low - 40))
	win.count:SetNumeric(true)
	win.count:SetMaxLetters(4)
	win.count:SetJustifyH("CENTER")
	win.count:SetText("1")
	win.more = Style.NewButton(win, "+", 32, 32)
	win.more:SetPoint("TOPLEFT", MID_X + 116, -(low - 40))
	local function Step(by)
		win.count:SetText(tostring(math.max(1, math.min((tonumber(win.count:GetText()) or 1) + by, 9999))))
	end
	win.less:SetScript("OnClick", function() Step(IsShiftKeyDown() and -10 or -1) end)
	win.more:SetScript("OnClick", function() Step(IsShiftKeyDown() and 10 or 1) end)
	Tip(win.less, "One less", "Hold Shift for 10.")
	Tip(win.more, "One more", "Hold Shift for 10.")
	local function Add()
		win.count:ClearFocus()
		ShowQueue()
		Queue.Add(picked, win.count:GetText())
	end
	win.count:SetScript("OnEnterPressed", Add)
	win.add = Style.GoButton(win, MID_W - 24 - 144, 32)
	win.add:SetPoint("TOPLEFT", MID_X + 156, -(low - 40))
	win.add:SetScript("OnClick", Add)
	win.addAll = Style.GoButton(win, MID_W - 24, 32)
	win.addAll:SetPoint("TOPLEFT", MID_X + 12, -low)
	win.addAll:SetScript("OnClick", function()
		Data.Forget()
		ShowQueue()
		Queue.Add(picked, Queue.Spare(picked.id))
	end)
	win.enchant = Style.GoButton(win, MID_W - 24, 32)
	win.enchant:SetPoint("TOPLEFT", MID_X + 12, -low)
	win.enchant:SetScript("OnClick", OnEnchantClick)
	win.items = MakeItems(low)
	Tip(win.enchant, "Enchant", "Yours: pick from the list. Someone else's: they put it in the bottom trade slot first.")
	win.game = Style.NewButton(win, "Pick the item in Blizzard's window", MID_W - 24, 32)
	win.game:SetPoint("TOPLEFT", MID_X + 12, -low)
	win.game:SetScript("OnClick", function()
		ns.UseGame(false, picked.id)
	end)

	-- Right
	for i, key in ipairs({ "toQueue", "route" }) do
		local b = Style.GoButton(win, 104, 24, Style.SMALL)
		b:SetPoint("TOPLEFT", win, "TOPLEFT", RIGHT_X + (i - 1) * 108, -(TOP - 28))
		b.line = Style.Fill(b, "OVERLAY", 0, Style.Accent())
		b.line:SetPoint("BOTTOMLEFT")
		b.line:SetPoint("BOTTOMRIGHT")
		b.line:SetHeight(2)
		win[key] = b
	end
	win.toQueue:SetScript("OnClick", function() ShowQueue() end)
	win.route:SetScript("OnClick", function() ShowRoute() end)
	Tip(win.toQueue, "Your queue", "What you're going to craft.")
	Tip(win.route, "Your recipe route", "Recipes to go and get, nearest first.")
	win.clear = Style.Link(win, "Clear")
	win.clear:SetPoint("TOPRIGHT", win, "TOPRIGHT", -PAD, -(TOP - 26))
	win.clear:SetScript("OnClick", function()
		if win.stops and win.stops:IsShown() then
			Route.Clear()
		else
			Queue.Clear()
		end
	end)
	win.queue = List(win, RIGHT_W, 40 * 7 + 4, 40, MakeQueueRow, FillQueueRow)
	win.queue:SetPoint("TOPLEFT", RIGHT_X, -TOP)
	win.empty = Style.Text(win.queue, Style.BODY, C.muted)
	win.empty:SetPoint("TOP", 0, -24)
	win.empty:SetText("Nothing queued yet.")
	win.shortHead = Head("STILL NEEDED", RIGHT_X, TOP + 300)
	win.total = Style.Text(win, Style.SMALL, C.muted)
	win.share = Style.GoButton(win, 92, 22, Style.SMALL)
	win.share:SetPoint("TOPRIGHT", win, "TOPRIGHT", -PAD, -(TOP + 294))
	win.share:Look(nil, "Shopping list", true)
	win.share:SetScript("OnClick", function()
		if win.copy and win.copy:IsShown() then
			win.copy:Hide()
		else
			ShowList("list")
		end
	end)
	Tip(win.share, "Shopping list", "Copy it, or use it in your auction addon.")
	win.total:SetPoint("RIGHT", win.share, "LEFT", -4, 0)
	win.short = List(win, RIGHT_W, 24 * 5 + 4, 24, MakeShortRow, FillShortRow)
	win.short:SetPoint("TOPLEFT", RIGHT_X, -(TOP + 320))
	win.status = Text(win, Style.BODY, RIGHT_X, TOP + 456, RIGHT_W)
	win.status:SetHeight(40)
	win.status:SetJustifyV("MIDDLE")
	win.status:SetWordWrap(true)
	win.go = Style.GoButton(win, RIGHT_W, 40, Style.BIG)
	win.go:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", RIGHT_X, PAD)
	win.go:SetScript("OnClick", function()
		if ns.isOpen then
			return CraftQueue.Go()
		end
		for _, b in ipairs(win.tabs) do
			if b.prof == Data.prof and b:IsShown() then
				return CastSpellByName(b.spell)
			end
		end
	end)
	ns.win = win
	ns.Place()
end

function ns.Refresh()
	if win and win:IsShown() then
		DrawTabs()
		DrawRecipes()
		DrawPicked()
		DrawQueue()
	end
end

-- The recipes were read, for the first time or again.
function ns.OnRead()
	if not win then
		return
	end
	local opts = Options()
	local id = picked and Data.byId[picked.id] and picked.id or lastPicked[Data.prof]
	local was = picked and picked.id
	picked = id and Data.byId[id] or nil
	if not picked then
		for _, r in ipairs((Data.Rows(opts))) do
			if r.id then
				picked = r
				break
			end
		end
	end
	if (picked and picked.id) ~= was then
		StartCount()
	end
	Data.Forget()
	if Route then
		Route.Tidy()
	end
	ns.Refresh()
end

function ns.ShowWindow()
	if not win then
		Build()
	end
	if not win:IsShown() then
		win:Show()
		Data.Forget()
		ns.Refresh()
	end
end

function ns.HideWindow()
	if win and win:IsShown() then
		win.search:ClearFocus()
		win.count:ClearFocus()
		if win.copy then
			win.copy:Hide()
		end
		win.items:Hide()
		if win.stops then
			win.stops:Hide()
		end
		for _, menu in ipairs(win.menus) do
			menu:Hide()
		end
		win:Hide()
	end
end

-- The window again from scratch, where it was, in the look that's chosen now.
function ns.Remake()
	local shown, routing = win and win:IsShown(), win and win.stops and win.stops:IsShown()
	if back then
		back:Hide()
		back = nil
	end
	if not win then
		return
	end
	local typed = win.search:GetText()
	ns.HideWindow()
	win = nil
	if shown then
		ns.ShowWindow()
		if (typed or "") ~= "" then
			win.search:SetText(typed)
		end
		if routing then
			ShowRoute()
		end
	end
end
function ns.SetLook(look)
	ns.db.look = look
	if Style.Choose(look) ~= Style.look then
		ns.Remake()
	end
end

-- The way back, above the game's window.
function ns.ShowBack(over)
	if not over then
		if back then
			back:Hide()
		end
		return
	end
	if not back then
		back = Style.NewButton(UIParent, "CraftQueue", 100, 24, Style.SMALL)
		back:SetFrameStrata("HIGH")
		back:SetScript("OnClick", ns.UseOurs)
		Tip(back, "Back to CraftQueue's window")
	end
	if back.over ~= over then
		back.over = over
		Style.Fit(back)
		back:ClearAllPoints()
		back:SetPoint("BOTTOMRIGHT", over, "TOPRIGHT", 0, 2)
	end
	back:Show()
end
