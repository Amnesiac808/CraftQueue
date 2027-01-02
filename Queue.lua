-- The queue: a list of different recipes, crafted one batch after another. The game wants a click or a key press for
-- each batch (tried 26 Dec 2026: CraftRecipe from a timer is blocked), so when one ends, the next waits for a click on
-- Craft next, or for the key bound to it.
local _, ns = ...
CraftQueue = {} -- the key binding calls CraftQueue.Go()
local CQ = CraftQueue
local Data = ns.Data
local Queue = { status = "" }
ns.Queue = Queue

BINDING_HEADER_CRAFTQUEUE = "CraftQueue"
BINDING_NAME_CRAFTQUEUE_GO = "Craft / Craft next"

local db, mine
local run -- the batch being made: { entry, left, began }
local going = false -- part way through the list: the button says Craft next

-- CraftQueueDB = { chars = { [GUID] = { name, at, queue = { { id, name, icon, prof, profName, count } } } },
-- log, size, pos, ... }. Saved for the whole account, so another character (or another addon) can see what's needed.
function Queue.Start(saved)
	db = saved
	db.chars = db.chars or {}
	db.log = db.log or {}
	db.needsClick = nil -- from 2.0.0
	local guid = UnitGUID("player")
	mine = db.chars[guid] or {}
	db.chars[guid] = mine
	mine.queue = mine.queue or {}
	local first, surname = (UnitNameUnmodified or UnitName)("player")
	mine.name = surname and surname ~= "" and (first .. " " .. surname) or first
end

function Queue.List()
	return mine.queue
end
function Queue.Mine() -- what is kept for this character
	return mine
end
function Queue.Running()
	return run
end
function Queue.Going()
	return going
end

local function Log(...)
	local t = { date("%d %b %H:%M:%S") }
	for i = 1, select("#", ...) do
		t[#t + 1] = tostring((select(i, ...)))
	end
	db.log[#db.log + 1] = table.concat(t, " ")
	while #db.log > 150 do
		table.remove(db.log, 1)
	end
end
Queue.Log = Log

local function Say(text)
	Queue.status = text
	mine.at = time()
	Data.Forget()
	ns.Refresh()
	Queue.NeedsNow() -- not later: you may be logging out
end
Queue.Say = Say

local function Casting()
	return (UnitCastingInfo("player")) ~= nil
end

local function IndexOf(entry)
	for i, e in ipairs(mine.queue) do
		if e == entry then
			return i
		end
	end
end

function Queue.Remove(entry)
	if run and run.entry == entry then
		return Say("Being made now. Move to stop it.")
	end
	local i = IndexOf(entry)
	if i then
		table.remove(mine.queue, i)
	end
	Say("")
end

function Queue.Up(entry)
	local i = IndexOf(entry)
	if i and i > 1 then
		mine.queue[i], mine.queue[i - 1] = mine.queue[i - 1], mine.queue[i]
	end
	Say(Queue.status)
end

function Queue.Clear()
	local keep = run and run.entry
	wipe(mine.queue)
	mine.queue[1] = keep
	going = false
	Say("")
end

-- Adds to the end, or in front of everything (first) for things the rest of the list needs.
function Queue.Add(r, count, first)
	if not r then
		return
	elseif not r.learned then
		return Say("You haven't learned " .. r.name .. ".")
	elseif not Data.Queueable(r.id) then
		return Say(Data.IsEnchant(r.id) and "Enchants can't be queued." or "That needs an item picked, so it can't be queued.")
	end
	count = math.floor(tonumber(count) or 0)
	if count < 1 then
		return Say("Not enough materials in your bags for " .. r.name .. ".")
	end
	local near = mine.queue[first and 1 or #mine.queue]
	if near and near.id == r.id then
		near.count = near.count + count
	else
		local e = { id = r.id, name = r.name, icon = r.icon, prof = Data.prof, profName = Data.profName, count = count }
		table.insert(mine.queue, first and 1 or #mine.queue + 1, e)
	end
	Say(("Added %d x %s."):format(count, r.name))
end

-- How many of a recipe are in the list.
function Queue.Queued(id)
	local n = 0
	for _, e in ipairs(mine.queue) do
		n = n + (e.id == id and e.count or 0)
	end
	return n
end

-- How many more the bags allow than are in the list already: what Add all adds. None while it's being made, as the bags
-- catch up a moment after the list.
function Queue.Spare(id)
	if run and run.entry.id == id then
		return 0
	end
	return math.max(Data.Craftable(id) - Queue.Queued(id), 0)
end

-- Goes through the list in order with what's in your bags. can[entry] is how many of it could be made by then, and
-- short is what the whole list still lacks: { { id, n } }. Things made higher up count for those below.
function Queue.Plan()
	local real, planned, can, short, order = {}, {}, {}, {}, {}
	local spare, held = {}, {} -- the bags alone, and what the whole list takes from them
	local function Stock(t, slot)
		if t[slot.id] == nil then
			t[slot.id] = Data.InBags(slot)
		end
		return t[slot.id]
	end
	local function Made(t, f, n)
		if f.out then
			t[f.out] = Stock(t, { id = f.out, ids = { f.out } }) + n * f.made
		end
	end
	for _, e in ipairs(mine.queue) do
		local f = Data.Recipe(e.id)
		local n = e.count
		for _, slot in ipairs(f.slots) do
			n = math.min(n, math.floor(Stock(real, slot) / slot.need))
		end
		for _, slot in ipairs(f.slots) do
			real[slot.id] = real[slot.id] - n * slot.need
			local want = slot.need * e.count
			local lack = math.max(want - Stock(planned, slot), 0)
			planned[slot.id] = planned[slot.id] - (want - lack)
			local mineNow = math.min(Stock(spare, slot), want - lack)
			spare[slot.id] = spare[slot.id] - mineNow
			if mineNow > 0 then
				held[slot.id] = (held[slot.id] or 0) + mineNow
			end
			if lack > 0 then
				if not short[slot.id] then
					order[#order + 1] = slot.id
				end
				short[slot.id] = (short[slot.id] or 0) + lack
			end
		end
		can[e] = n
		Made(real, f, n)
		Made(planned, f, e.count)
	end
	local list = {}
	for _, id in ipairs(order) do
		list[#list + 1] = { id = id, n = short[id] }
	end
	return can, list, held
end

-- The first thing in the list this profession can make right now, and what stands in the way when there is none.
local function NextEntry()
	local other, short
	Data.Forget()
	for _, e in ipairs(mine.queue) do
		if e.prof ~= Data.Profession() then
			other = other or e
		elseif Data.Craftable(e.id) > 0 then
			return e
		else
			short = short or e
		end
	end
	if short then
		return nil, "Not enough materials in your bags for " .. short.name .. "."
	elseif other then
		return nil, "Open " .. (other.profName or "the other profession") .. " to go on."
	end
	return nil, "All done."
end

local function Finish(text)
	run, going = nil, false
	Log("end:", text)
	Say(text)
end

-- Why a batch stopped, in the game's own words if it gave any: Mooncloth away from a Moonwell, a full bag.
local function Stopped(batch, otherwise)
	if batch.why then
		return Finish(("Couldn't make %s: %s"):format(batch.entry.name, batch.why))
	end
	Finish(otherwise or "Stopped at " .. batch.entry.name .. ". Press Craft to go on.")
end
local enchant -- the one being put on: { id, name, theirs = on the item in the trade window }
function Queue.OnGameError(text)
	if (run or enchant) and type(text) == "string" and text ~= "" then
		(run or enchant).why = text:find("[%.!%?]$") and text or text .. "."
	end
end

-- The item the other player put in the trade window's bottom slot, the one that isn't traded.
local function Slot()
	return TRADE_ENCHANT_SLOT or 7
end
function Queue.TradeItem()
	local name = TradeFrame and TradeFrame:IsShown() and GetTradeTargetItemInfo and GetTradeTargetItemInfo(Slot())
	return name and name ~= "" and name or nil
end

-- The game asks first when the item is already enchanted, or would bind to you.
local function GameAsks()
	for _, which in ipairs({ "REPLACE_ENCHANT", "BIND_ENCHANT", "TRADE_REPLACE_ENCHANT", "TRADE_POTENTIAL_BIND_ENCHANT" }) do
		if StaticPopup_Visible and StaticPopup_Visible(which) then
			return true
		end
	end
	return false
end

-- item: one of yours from Data.Targets. Started without one, as the game's own window does when none is picked, the game
-- waits for a click on an item. For one in the trade window this does that click too. Only ever from a click.
function Queue.Enchant(r, item)
	if not r or run or Casting() then
		return
	elseif not ns.isOpen then
		return Say("Open Enchanting first.")
	elseif InCombatLockdown() then
		return Say("Can't enchant in combat.")
	end
	if item and not (C_Item.DoesItemExist(item.at) and C_Item.GetItemGUID(item.at) == item.guid) then
		return Say(item.name .. " has moved. Pick it again.")
	end
	local theirs = not item and Queue.TradeItem() or nil
	local e = { id = r.id, name = r.name, theirs = theirs ~= nil }
	enchant = e
	if item then
		C_TradeSkillUI.CraftEnchant(r.id, 1, nil, item.at)
	else
		C_TradeSkillUI.CraftRecipe(r.id, 1)
	end
	local asked = SpellIsTargeting()
	if asked and theirs then
		ClickTargetTradeButton(Slot())
	end
	local asking = SpellIsTargeting()
	Log("enchant", r.id, r.name, theirs and "trade" or item and "list" or "own", "asked", asked, "still asking", asking)
	if e ~= enchant then
		return -- blocked, and OnBlocked has said so
	elseif asking then
		return Say(theirs and "Click their item in the trade window." or "Now click the item.")
	end
	Say("Enchanting " .. (theirs or item and item.name or "it") .. ".")
	C_Timer.After(2, function()
		if enchant == e and not e.began and not Casting() and not SpellIsTargeting() and not GameAsks() then
			Log("enchant didn't start", e.why)
			Say(e.why and "Couldn't enchant it: " .. e.why or "The enchant didn't start. Try again.")
			enchant = nil
		end
	end)
end

local function OnEnchant(event)
	if event == "UNIT_SPELLCAST_START" then
		enchant.began, enchant.why, enchant.theirs = true, nil, enchant.theirs or Queue.TradeItem() ~= nil
		return Say("Enchanting.")
	end
	local e = enchant
	enchant = nil
	Log("enchant", event, e.why)
	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		Say(e.name .. (e.theirs and " is ready. Now accept the trade." or " is on."))
	else
		Say(e.why and "Couldn't enchant it: " .. e.why or "The enchant failed.")
	end
end

-- Starts the next batch. Only ever from a click or a key press.
function CQ.Go()
	if not db or not ns.isOpen or run or Casting() then
		return
	elseif InCombatLockdown() then
		return Finish("Can't craft in combat.")
	end
	local entry, why = NextEntry()
	if not entry then
		return Finish(why)
	end
	local n = math.min(entry.count, Data.Craftable(entry.id))
	local batch = { entry = entry, left = n }
	run, going, enchant = batch, true, nil
	-- Craft before touching the window: greying out the button that's being clicked ends the click, and the game then
	-- blocks this (2.0.1).
	C_TradeSkillUI.CraftRecipe(entry.id, n)
	if run ~= batch then
		return -- blocked, and OnBlocked has said so
	end
	Log("start", entry.id, entry.name, n, "of", entry.count)
	Say(("Making %s, %d to go."):format(entry.name, n))
	C_Timer.After(2, function()
		if run == batch and not batch.began and not Casting() then
			Stopped(batch, entry.name .. " didn't start. Try again.")
		end
	end)
end

local function AskForNext()
	-- A moment for the bags to catch up: bolts just made may go in the next item.
	C_Timer.After(0.6, function()
		if not going or run or not ns.isOpen then
			return
		end
		local entry, why = NextEntry()
		if not entry then
			return Finish(why)
		end
		PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
		Say("Press Craft next for " .. entry.name .. ".")
	end)
end

local function TakeOne(entry)
	entry.count = entry.count - 1
	local i = entry.count <= 0 and IndexOf(entry)
	if i then
		table.remove(mine.queue, i)
	end
end

-- Something in the list was made without the Craft button, as in Blizzard's window.
local function OnMadeElsewhere(spell)
	for _, e in ipairs(mine.queue) do
		if e.id == spell then
			TakeOne(e)
			Log("made elsewhere", e.name, "left", e.count)
			return Say(run and Queue.status or e.count > 0 and ("%s, %d to go."):format(e.name, e.count) or e.name .. " done.")
		end
	end
end

local function OnMade()
	local entry = run.entry
	TakeOne(entry)
	run.left = run.left - 1
	if run.left > 0 then
		return Say(("Making %s, %d to go."):format(entry.name, run.left))
	end
	Log("batch done", entry.name)
	run = nil
	if going then
		Say(entry.name .. " done.")
		AskForNext()
	else
		Finish("Stopped.")
	end
end

-- A failed cast can be a passing one, such as a cast that was still ending. It has only stopped if nothing is being
-- made a moment later.
local function OnFailed(event)
	local batch, left = run, run.left
	Log(event, batch.entry.name, "left", left)
	C_Timer.After(1.2, function()
		if run ~= batch or run.left ~= left or Casting() then
			return
		end
		Stopped(batch)
	end)
end

function Queue.OnSpell(event, spell)
	if enchant and spell == enchant.id then
		return OnEnchant(event)
	end
	if not run or spell ~= run.entry.id then
		if event == "UNIT_SPELLCAST_SUCCEEDED" then
			OnMadeElsewhere(spell)
		end
	elseif event == "UNIT_SPELLCAST_START" then
		run.began, run.why = true, nil
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		run.began = true
		OnMade()
	else
		OnFailed(event)
	end
end

-- The game stopped the addon from doing something.
function Queue.OnBlocked(event, what)
	Log(event, what, run and run.entry.name or "")
	if enchant and not SpellIsTargeting() then -- still asking: the click on the item can be done by hand
		enchant = nil
		Say("The game blocked that. Try again, or use Blizzard's window.")
	elseif run and not run.began then
		Finish("The game blocked that. Try again.")
	end
end

-- A batch the game dropped without a word mustn't leave the list stuck.
function Queue.Tick(elapsed)
	if run then
		run.idle = Casting() and 0 or (run.idle or 0) + elapsed
		if run.idle > 5 then
			Stopped(run)
		end
	end
end

function Queue.OnOpen()
	if run and not Casting() then
		run = nil
	end
end
function Queue.OnClose()
	going = false
end

----------------------------------------------------------------------------
-- The shopping list, for other addons. API.md describes it: only add to it, never change or remove.
----------------------------------------------------------------------------

-- What this character's queue still needs beyond the bags, as { { id = item, n = how many, name = its name or nil,
-- vendor = what a vendor charges for one, if it's cheaper there }, ... }. Always a new table. Returns nil while the
-- game can't say what a queued recipe takes, so an empty list really means nothing is needed.
-- Second, { [item] = how many of those in the bags the queue will use }, so they aren't sold. Nil when the list is.
function CQ.Needs()
	if not mine then
		return
	end
	for _, e in ipairs(mine.queue) do
		if #Data.Recipe(e.id).slots == 0 then
			return
		end
	end
	Data.Forget()
	local _, list, held = Queue.Plan()
	for _, t in ipairs(list) do
		local each, how = ns.Money.Each(t.id)
		t.vendor = how == "vendor" and each or nil
		t.name = Data.ItemName(t.id)
	end
	return list, held
end

-- Calls listener(needs, held) when either changes: at once when the queue does, a moment later when the bags do. True
-- once it's added.
local listeners, last, soon = {}, nil, false
local function Sign(list, held)
	local t = {}
	for id, n in pairs(held) do
		t[#t + 1] = id .. "=" .. n
	end
	table.sort(t)
	for _, x in ipairs(list) do
		t[#t + 1] = x.id .. ":" .. x.n
	end
	return table.concat(t, ",")
end
function CQ.OnNeedsChanged(listener)
	if type(listener) ~= "function" then
		return false
	end
	for _, f in ipairs(listeners) do
		if f == listener then
			return true
		end
	end
	if #listeners == 0 then -- from now on it's kept up to date
		local list, held = CQ.Needs()
		last = list and Sign(list, held)
	end
	listeners[#listeners + 1] = listener
	return true
end
function Queue.NeedsNow()
	if #listeners == 0 then
		return
	end
	local list, held = CQ.Needs()
	local sign = list and Sign(list, held)
	if not sign or sign == last then
		return
	end
	last = sign
	for _, f in ipairs(listeners) do
		local ok, err = pcall(f, CQ.Needs()) -- lists of its own, so none can spoil another's
		if not ok then
			geterrorhandler()(err)
		end
	end
end
function Queue.NeedsSoon()
	if not soon and #listeners > 0 then
		soon = true
		C_Timer.After(0.3, function()
			soon = false
			Queue.NeedsNow()
		end)
	end
end

-- The list as text. "list": a line for each, "20 Silk Cloth". "search": what the auction house search box of aux and
-- TradeSkillMaster takes, without what a vendor sells for less. Nil and why not if there's nothing to give.
local WAIT = "Still loading names. Try again in a moment."
function CQ.NeedsText(kind)
	local list = CQ.Needs()
	if not list then
		return nil, WAIT
	end
	local out = {}
	for _, t in ipairs(list) do
		if kind ~= "search" or not t.vendor then
			if not t.name then
				return nil, WAIT
			end
			out[#out + 1] = kind == "search" and t.name .. "/exact" or t.n .. " " .. t.name
		end
	end
	if #out == 0 then
		return nil, #list > 0 and "A vendor sells everything you still need." or "You don't need anything."
	end
	return table.concat(out, kind == "search" and ";" or "\n")
end

function Queue.HasAuctionator()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	return api and api.CreateShoppingList and api.ConvertToSearchString and api or nil
end

-- Makes Auctionator's list "CraftQueue", or replaces it. At the auction house Auctionator then searches for it.
function CQ.SendToAuctionator()
	local api, list = Queue.HasAuctionator(), CQ.Needs()
	if not api then
		return Say("Auctionator isn't on.")
	elseif not list then
		return Say(WAIT)
	end
	local terms = {}
	for _, t in ipairs(list) do
		if not t.vendor then
			if not t.name then
				return Say(WAIT)
			end
			local ok, term = pcall(api.ConvertToSearchString, "CraftQueue", { searchString = t.name, isExact = true, quantity = t.n })
			terms[#terms + 1] = ok and term or nil
		end
	end
	if #terms == 0 then
		return Say(#list > 0 and "A vendor sells everything you still need." or "You don't need anything.")
	end
	local ok = pcall(api.CreateShoppingList, "CraftQueue", "CraftQueue", terms)
	Say(ok and 'Auctionator has it as the list "CraftQueue".' or "Auctionator didn't take the list.")
end
