-- Events, and which window you see: CraftQueue's, or the game's own.
--
-- The game's window stays open underneath, see-through and tiny, because closing it closes the profession. So Escape
-- and the profession key still work as usual, and nothing of the game's is replaced.
local _, ns = ...
local Data, Queue = ns.Data, ns.Queue
local TINY = 0.02

local db
local theirScale -- the game window's own scale while ours stands in for it
local forNow = false -- the game's window until this profession is closed (to pick an item to enchant)

local function InTheWay(f) -- the game won't let its window be scaled in combat if it's protected
	return InCombatLockdown() and f.IsProtected and f:IsProtected()
end

local function HideGame()
	local f = ProfessionsFrame
	if not f then
		return true
	end
	if f:GetScale() > TINY * 1.5 then -- also when the game has just given it its scale back
		if InTheWay(f) then
			return false
		elseif not f:IsShown() then
			return true
		end
		theirScale = theirScale or f:GetScale()
		f:SetScale(TINY)
	end
	f:SetAlpha(0)
	return true
end

-- The game's two Create buttons grow to fit their words but never shrink, and words measured while the window is tiny
-- come out hugely wide: they'd reach across the screen until a reload. So they get their width again. Only the width is
-- set, and none of the game's own code is called, so its buttons keep working.
local function FitGame()
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	if not page or theirScale then
		return
	end
	for _, key in ipairs({ "CreateButton", "CreateAllButton" }) do
		local b = page[key]
		if b and not InTheWay(b) then
			b:SetWidth(math.max(80, b:GetTextWidth() + (b.fitTextWidthPadding or 30))) -- 80 is what the game starts them at
		end
	end
end

-- Everything else in that window that was measured while it was tiny: the recipe's name and text, and what other addons
-- add to it (AuctionMaster's tab came out as a line across the screen). Setting the search to what it already is makes
-- the game fill its window again, by itself, and the other addons follow. Opening a recipe alone doesn't refill the list.
local function LayOutGame(recipe)
	if not ns.isOpen or theirScale or C_TradeSkillUI.IsDataSourceChanging() then
		return
	end
	local text = C_TradeSkillUI.GetRecipeItemNameFilter()
	C_TradeSkillUI.SetRecipeItemNameFilter(text ~= "" and text or nil)
	if recipe then
		C_TradeSkillUI.OpenRecipe(recipe)
	end
	FitGame()
end

local openNext -- the recipe to open in the game's window once it's back at its own size
local function ShowGame()
	local f = ProfessionsFrame
	if not f or not theirScale or InTheWay(f) then
		return
	end
	f:SetScale(theirScale)
	f:SetAlpha(1)
	theirScale = nil
	FitGame()
	local recipe = openNext
	openNext = nil
	C_Timer.After(0, function() LayOutGame(recipe) end) -- once it's drawn at its own size
	C_Timer.After(0.3, LayOutGame) -- and again, for anything that came in between
end

-- Called a few times a second while a profession is open, and whenever something changes.
local function Sync()
	local f = ProfessionsFrame
	local book = f and f:IsShown() and f.BookPage and f.BookPage:IsShown()
	-- When you're dead the game opens its window but can't open the profession in it. Ours then shows what it last read.
	local open = ns.isOpen or (f and f:IsShown() and Data.prof ~= nil)
	local ours = open and not db.useGame and not forNow and not book and not Data.NotYours()
	if ours and HideGame() then
		ns.ShowWindow()
	else
		ns.HideWindow()
		ShowGame()
	end
	ns.ShowBack(open and (db.useGame or forNow) and not book and f and f:IsShown() and f or nil)
end
ns.Sync = Sync

-- recipe: the one to show there.
function ns.UseGame(always, recipe)
	db.useGame, forNow, openNext = always or db.useGame, not always, recipe
	Sync()
end
function ns.UseOurs()
	db.useGame, forNow, openNext = nil, false, nil
	Sync()
end

-- The X. The game's window can be left behind when no profession is open in it, or in combat.
function ns.Close()
	C_TradeSkillUI.CloseTradeSkill()
	C_Timer.After(0, function()
		local f = ProfessionsFrame
		if f and f:IsShown() and not InTheWay(f) then
			if InCombatLockdown() then
				f:Hide()
			else
				HideUIPanel(f)
			end
		end
		Sync()
	end)
end

-- The list changes several times in a row when a profession opens; it's read once they're through.
local waiting, tries = false, 0
local function ReadSoon()
	if waiting then
		return
	end
	waiting = true
	C_Timer.After(0.1, function()
		waiting = false
		if not ns.isOpen or Data.NotYours() then -- someone else's list mustn't pass for yours
			return
		end
		if Data.Read() then
			tries = 0
			ns.OnRead()
		elseif tries < 20 then
			tries = tries + 1
			C_Timer.After(0.25, ReadSoon)
		end
	end)
end

local redraw = false
local function RefreshSoon()
	if not redraw then
		redraw = true
		C_Timer.After(0.1, function()
			redraw = false
			Data.Forget()
			ns.Refresh()
		end)
	end
end

local Money = ns.Money
-- Prices are worked out once and kept until something changes them.
local function PricesChanged()
	Money.Forget()
	if ns.isOpen then
		RefreshSoon()
	end
end

local frame = CreateFrame("Frame")
local since = 0
local state -- open or not, dead or not: what the Craft button depends on
frame:SetScript("OnUpdate", function(_, elapsed)
	since = since + elapsed
	if since < 0.2 then
		return
	end
	if ns.isOpen then
		Queue.Tick(since)
	end
	if ns.isOpen or theirScale or (ProfessionsFrame and ProfessionsFrame:IsShown()) then
		Sync()
		local now = tostring(ns.isOpen) .. tostring(UnitIsDeadOrGhost("player"))
		if now ~= state then
			state = now
			ns.Refresh()
		end
	end
	since = 0
end)
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, a, b, c)
	if event == "ADDON_LOADED" then
		if a ~= "CraftQueue" then
			return
		end
		CraftQueueDB = CraftQueueDB or {}
		db = CraftQueueDB
		ns.db = db
		Queue.Start(db)
		frame:UnregisterEvent("ADDON_LOADED")
		for _, e in ipairs({
			"TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
			"NEW_RECIPE_LEARNED", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "MERCHANT_SHOW", "PLAYER_REGEN_ENABLED",
			"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "UI_ERROR_MESSAGE", "PLAYER_LOGIN", "TAXIMAP_OPENED",
			"AUCTION_HOUSE_SHOW", "TRADE_SHOW", "TRADE_CLOSED", "TRADE_UPDATE", "TRADE_TARGET_ITEM_CHANGED",
		}) do
			frame:RegisterEvent(e)
		end
		for _, e in ipairs({ "START", "SUCCEEDED", "FAILED", "INTERRUPTED" }) do
			frame:RegisterUnitEvent("UNIT_SPELLCAST_" .. e, "player")
		end
	elseif event == "TRADE_SKILL_SHOW" then
		ns.isOpen = true
		Money.Forget() -- prices get older while the window is shut
		if Money.Listen then
			Money.Listen(PricesChanged)
		end
		Queue.OnOpen()
		Sync()
		C_Timer.After(0, Sync)
		ReadSoon()
	elseif event == "TRADE_SKILL_CLOSE" then
		ns.isOpen, forNow = false, false
		Queue.OnClose()
		C_Timer.After(0, Sync) -- once the game has closed its own window, or opened the next profession
	elseif event == "PLAYER_REGEN_ENABLED" then
		Sync()
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		if a == "CraftQueue" then
			Queue.OnBlocked(event, b)
		end
	elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" or event == "NEW_RECIPE_LEARNED" then
		ReadSoon()
	elseif event == "BAG_UPDATE_DELAYED" then
		Queue.NeedsSoon()
		if ns.isOpen then
			RefreshSoon()
		end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		if ns.isOpen then
			PricesChanged()
		end
	elseif event == "PLAYER_LOGIN" then
		if ns.Route then -- a new file: not there until the game is restarted
			ns.Route.Start()
		end
	elseif event == "TAXIMAP_OPENED" then
		if ns.Route and ns.Route.LearnFlights then
			ns.Route.LearnFlights()
		end
	elseif event == "UI_ERROR_MESSAGE" then -- its number, its text
		Queue.OnGameError(b)
	elseif event == "AUCTION_HOUSE_SHOW" then
		local list = Queue.HasAuctionator() and CraftQueue.Needs()
		if list and #list > 0 then
			CraftQueue.SendToAuctionator() -- its own shopping list, up to date for this visit
		end
	elseif event == "TRADE_SHOW" or event == "TRADE_CLOSED" or event == "TRADE_UPDATE" or event == "TRADE_TARGET_ITEM_CHANGED" then
		if ns.isOpen then
			RefreshSoon() -- the Enchant button says whose item it is
		end
	elseif event == "MERCHANT_SHOW" then
		Money.ReadMerchant()
	else -- a spell cast: unit, cast GUID, spell
		Queue.OnSpell(event, c)
	end
end)

SLASH_CRAFTQUEUE1 = "/craftqueue"
SLASH_CRAFTQUEUE2 = "/cq"
SlashCmdList.CRAFTQUEUE = function(msg)
	msg = (msg or ""):lower():match("^%s*(%S*)")
	if msg == "reset" then
		db.pos, db.size, db.useGame, forNow = nil, nil, nil, false
		ns.Place()
		Sync()
		print("CraftQueue: window reset.")
	elseif msg == "forever" or msg == "modern" or msg == "ellesmere" then
		ns.SetLook(msg)
	else
		print("CraftQueue: open a profession to start. /cq reset resets the window. /cq forever, modern or ellesmere changes the look.")
	end
end
