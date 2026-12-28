-- CraftQueue's looks.
--   modern: Materialist's Modern skin, flat and dark with 1-pixel borders and a green accent.
--   ellesmere: only offered with EllesmereUI on. With its Blizzard Skins+ module, EllesmereUI draws the
--     window itself, through its skinning API (SKINNING_API.md there). Without that module there's no such API, and it's
--     Modern in EllesmereUI's accent colour and font. Materialist does the same.
--   forever: the game's own window, buttons and boxes, from art that ships with it. What you get until you choose another.
-- The rest of the addon only asks for a window, a button or a box, and never which look it is.

local _, ns = ...
ns = ns or {}
local Style = {}
ns.Style = Style

local WHITE = "Interface\\Buttons\\WHITE8x8"
local SIDES = { "TOP", "BOTTOM", "LEFT", "RIGHT" }

-- Every panel takes its text sizes and colours from here (tests/draw.lua checks the sizes).
-- Three sizes, far enough apart to tell: about 13, 16 and 18 screen pixels at the game's usual scale. What matters
-- more is brighter, what matters less is grey. Gaps and sizes are 4, 8, 12, 16, 24, 32 or 48, with more around a
-- group than inside it.
Style.SMALL, Style.BODY, Style.BIG = 11, 13, 15

local C = {
	window = { 0.07, 0.07, 0.08, 1 }, -- solid: names and health bars in the world showed through at 0.95
	titleBar = { 0.035, 0.035, 0.04, 1 },
	edge = { 0, 0, 0, 1 },
	list = { 0.025, 0.025, 0.03, 0.75 },
	listEdge = { 0.17, 0.17, 0.19, 1 },
	button = { 0.15, 0.15, 0.17, 1 },
	pressed = { 0.1, 0.1, 0.11, 1 },
	input = { 0.03, 0.03, 0.035, 1 },
	control = { 0.4, 0.4, 0.44, 1 }, -- round a box you can type in or tick: 3 to 1 against the window
	on = { 0.26, 0.26, 0.29, 1 }, -- the picked one of a few buttons
	thumb = { 0.45, 0.45, 0.5, 0.8 },
	accent = { 0.2, 0.82, 0.58 }, -- Materialist's green
	amber = { 0.95, 0.68, 0.2 },
	bad = { 1, 0.45, 0.4 },
	white = { 1, 1, 1 },
	text = { 0.92, 0.92, 0.92 },
	muted = { 0.58, 0.58, 0.62 },
}
Style.C = C

local PLAIN, GAME = {}, { -- the colours that differ on the game's own art
	list = { 0, 0, 0, 0.55 },
	listEdge = { 0.45, 0.4, 0.3, 1 },
	on = { 0.36, 0.28, 0.1, 0.9 },
	thumb = { 0.62, 0.52, 0.32, 0.9 },
	accent = { 1, 0.82, 0 }, -- the game's gold
	amber = { 1, 0.6, 0.25 }, -- further from the gold
	text = { 1, 1, 1 },
	muted = { 0.74, 0.71, 0.65 },
}
for k in pairs(GAME) do
	PLAIN[k] = C[k]
end

Style.LOOKS = { { "forever", "WoW Forever" }, { "modern", "Modern" }, { "ellesmere", "EllesmereUI" } }
Style.look = "modern"

function Style.HasEllesmere()
	return type(_G.EllesmereUI) == "table"
end

-- EllesmereUI's skinning API, once it has handed it over (at login, and not if it's switched off there for CraftQueue).
local skin
if Style.HasEllesmere() and type(EllesmereUI.RegisterSkin) == "function" then
	pcall(EllesmereUI.RegisterSkin, "CraftQueue", function(api)
		skin = api
		if type(api.OnLooksChanged) == "function" then
			api.OnLooksChanged(function()
				if ns.Remake and Style.look == "ellesmere" then
					ns.Remake()
				end
			end)
		end
	end)
end
-- Has EllesmereUI draw a part. False if it isn't there to, or it went wrong.
local function Hook(part, ...)
	return Style.look == "ellesmere" and skin and type(skin[part]) == "function" and pcall(skin[part], ...) or false
end

-- The look a choice comes to: the game's own until another is chosen. EllesmereUI's needs it to be on.
function Style.Choose(choice)
	if choice == "ellesmere" then
		return Style.HasEllesmere() and "ellesmere" or "modern"
	end
	return choice == "modern" and "modern" or "forever"
end

-- EllesmereUI's own drawing, or only its colours?
function Style.Hooked()
	return Style.look == "ellesmere" and skin ~= nil
end

-- EllesmereUI's accent, else Materialist's green. The game's gold on its own art.
function Style.Accent()
	local eu = _G.EllesmereUI
	local c = Style.look == "ellesmere" and type(eu) == "table" and eu.ELLESMERE_GREEN
	if type(c) == "table" and type(c.r) == "number" then
		return { c.r, c.g, c.b }
	end
	return C.accent
end

-- A button's fill and the colour of the small text on it. "go": the one main button of a panel. "quiet": the same
-- job on the rows under it. "warn": it wants a second click. Grey text looks dirty on a coloured fill, so each has
-- its own. The accent can be EllesmereUI's, so its dark shades are worked out here and nowhere else.
local TINTS = { go = 0.42, quiet = 0.26, warn = 0.42 }
function Style.Tint(kind)
	local c, k = kind == "warn" and C.amber or Style.Accent(), TINTS[kind]
	local small = kind == "warn" and { 1, 0.93, 0.8 } or { 0.88, 0.95, 0.9 }
	return { c[1] * k, c[2] * k, c[3] * k }, small
end

-- EllesmereUI's font and outline, else the game's.
local fontPath, fontFlags
local function FontPath()
	if fontPath then
		return fontPath, fontFlags
	end
	local eu = _G.EllesmereUI
	if Style.look == "ellesmere" and type(eu) == "table" and type(eu.GetFontPath) == "function" then
		local ok, path = pcall(eu.GetFontPath)
		if ok and type(path) == "string" and path ~= "" then
			fontPath, fontFlags = path, ""
			if type(eu.GetFontOutlineFlag) == "function" then
				local ok2, flag = pcall(eu.GetFontOutlineFlag)
				fontFlags = ok2 and type(flag) == "string" and flag or ""
			end
			return fontPath, fontFlags
		end
	end
	local path, _, flags = GameFontHighlight:GetFont()
	return path, flags or ""
end

function Style.SetFont(fs, size)
	local path, flags = FontPath()
	if path then
		fs:SetFont(path, size, flags)
	end
end

-- A text line: size in points, colour {r, g, b}.
function Style.Text(parent, size, color, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	Style.SetFont(fs, size or Style.BODY)
	local c = color or C.text
	fs:SetTextColor(c[1], c[2], c[3])
	fs:SetWordWrap(false)
	return fs
end

-- Font objects for buttons: white, grey when disabled (a grey you can still read, as it may say why), and the accent.
local fonts = {}
function Style.ButtonFonts(size)
	local key = Style.look .. size
	if not fonts[key] then
		local path, flags = FontPath()
		fonts[key] = {}
		for i, c in ipairs({ C.white, C.muted, Style.Accent() }) do
			local font = CreateFont("CraftQueueFont" .. key .. i)
			if path then
				font:SetFont(path, size, flags)
			end
			font:SetTextColor(c[1], c[2], c[3])
			fonts[key][i] = font
		end
	end
	return fonts[key][1], fonts[key][2], fonts[key][3]
end

-- One screen pixel, in the frame's units.
local function OnePixel(frame)
	if PixelUtil and PixelUtil.GetNearestPixelSize and frame.GetEffectiveScale then
		local ok, size = pcall(PixelUtil.GetNearestPixelSize, 1, frame:GetEffectiveScale(), 1)
		if ok and type(size) == "number" and size > 0 then
			return size
		end
	end
	return 1
end

-- How thick a 1-pixel line is drawn: a hair over, as the game rounds both edges and one a hair under can vanish.
local function Pixel(frame)
	return OnePixel(frame) * 1.002
end
Style.Pixel = Pixel

-- A place or size in whole screen pixels. At most interface scales 48 units aren't, so every second row of a list
-- would sit half a pixel off and lose the top line of its boxes.
function Style.Snap(frame, v)
	local px = OnePixel(frame)
	return math.floor(v / px + 0.5) * px
end

-- Puts a frame somewhere, moved less than a pixel so its corner is on a whole one.
function Style.Put(frame, point, to, toPoint, x, y)
	frame:ClearAllPoints()
	frame:SetPoint(point, to, toPoint, x, y)
	local left, top = frame:GetLeft(), frame:GetTop()
	if left and top then
		frame:ClearAllPoints()
		frame:SetPoint(point, to, toPoint, x + Style.Snap(frame, left) - left, y + Style.Snap(frame, top) - top)
	end
end

-- The window's size, a percentage set with the - and + in its title bar.
function Style.Size()
	return type(CraftQueueDB) == "table" and tonumber(CraftQueueDB.size) or 100
end

-- Gives a window its size on the screen, whatever the interface scale. That differs between characters: EllesmereUI
-- sets its own where it's on, and the game's is used where it's off (1.22.0: the same window was a fifth bigger on
-- one). At 100% one unit is one screen pixel, or more on a screen over 1440 lines so the text stays readable.
function Style.Fit(frame)
	local _, lines = 0, nil
	if GetPhysicalScreenSize then
		_, lines = GetPhysicalScreenSize()
	end
	local parent = frame:GetParent()
	local theirs = parent and parent:GetEffectiveScale()
	if lines and lines > 0 and theirs and theirs > 0 then
		frame:SetScale(768 / math.min(lines, 1440) * Style.Size() / 100 / theirs)
	end
end

-- The 1-pixel lines drawn so far, to set their thickness again when a window's size changes.
local thin = {}
local function Thin(frame, line, across)
	thin[#thin + 1] = { frame, line, across }
	line[across and "SetHeight" or "SetWidth"](line, Pixel(frame))
end
Style.Thin = Thin

-- Puts a look on. Only what's made after this wears it.
function Style.Wear(choice)
	Style.look = Style.Choose(choice)
	for k, c in pairs(Style.look == "forever" and GAME or PLAIN) do
		C[k] = c
	end
	fontPath, fontFlags, thin = nil, nil, {}
end
function Style.Rethin()
	for _, t in ipairs(thin) do
		t[2][t[3] and "SetHeight" or "SetWidth"](t[2], Pixel(t[1]))
	end
end

function Style.Fill(frame, layer, sublevel, color)
	local t = frame:CreateTexture(nil, layer, nil, sublevel)
	t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return t
end
local Fill = Style.Fill

-- A flat background with a 1-pixel border, drawn on the frame itself so its own text stays on
-- top. place anchors the background; it fills the frame without one. Returns the background and
-- the four border lines.
function Style.Flat(frame, bg, edge, place)
	local back = Fill(frame, "BACKGROUND", -7, bg)
	if place then
		place(back)
	else
		back:SetAllPoints()
	end
	local lines = {}
	for _, side in ipairs(SIDES) do
		local line = Fill(frame, "BORDER", 7, edge)
		if side == "TOP" or side == "BOTTOM" then
			line:SetPoint(side .. "LEFT", back)
			line:SetPoint(side .. "RIGHT", back)
			Thin(frame, line, true)
		else
			line:SetPoint("TOP" .. side, back)
			line:SetPoint("BOTTOM" .. side, back)
			Thin(frame, line)
		end
		lines[#lines + 1] = line
	end
	return back, lines
end

-- The box round a list.
function Style.Inset(frame)
	if Hook("Panel", frame, { inset = true }) then
		return
	elseif Style.look ~= "forever" then
		return Style.Flat(frame, C.list, C.listEdge)
	end
	Fill(frame, "BACKGROUND", -7, C.list):SetAllPoints()
	if not (NineSliceUtil and pcall(NineSliceUtil.ApplyLayoutByName, frame, "InsetFrameTemplate")) then
		Style.Flat(frame, { 0, 0, 0, 0 }, C.listEdge)
	end
end

-- The box of something that opens on top of the window: solid, with an edge you can see.
function Style.Pop(frame)
	if Style.look == "forever" then
		Style.Flat(frame, { 0.06, 0.05, 0.04, 1 }, C.listEdge)
	elseif not Hook("Panel", frame) then
		Style.Flat(frame, { 0.1, 0.1, 0.11, 1 }, C.control)
	end
end

-- Hides a template's own art (a button's left, middle and right pieces).
function Style.Fade(frame)
	if not (frame and frame.GetRegions) then
		return
	end
	for _, region in ipairs({ frame:GetRegions() }) do
		if region.GetObjectType and region:GetObjectType() == "Texture" then
			region:SetAlpha(0)
		end
	end
end

-- A window: dark, with a title bar, an accent line under it, the title, and an X to close.
function Style.Window(frame, title)
	local hooked = Hook("Shell", frame)
	local px = Pixel(frame)
	local bar = Fill(frame, "BACKGROUND", -6, hooked and { 0, 0, 0, 0 } or C.titleBar)
	bar:SetPoint("TOPLEFT", px, -px)
	bar:SetPoint("TOPRIGHT", -px, -px)
	bar:SetHeight(24)
	if not hooked then
		Style.Flat(frame, C.window, C.edge)
		local a = Style.Accent()
		local line = Fill(frame, "BORDER", 6, { a[1], a[2], a[3], 0.6 })
		line:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
		line:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT")
		Thin(frame, line, true)
	end
	local text = Style.Text(frame, Style.BODY, C.white)
	text:SetPoint("CENTER", bar)
	text:SetText(title)
	local close = CreateFrame("Button", nil, frame)
	close:SetSize(20, 20)
	close:SetPoint("RIGHT", bar, "RIGHT", -2, 0)
	frame.titleBar, frame.titleText, frame.closeButton = bar, text, close
	if Hook("CloseButton", close) then
		return bar
	end
	local bars = {}
	for i, angle in ipairs({ 45, -45 }) do
		local b = close:CreateTexture(nil, "OVERLAY")
		b:SetColorTexture(0.75, 0.75, 0.75, 1)
		b:SetSize(12, 1.5)
		b:SetPoint("CENTER")
		if b.SetRotation then
			b:SetRotation(math.rad(angle))
		end
		bars[i] = b
	end
	close:SetScript("OnEnter", function()
		local c = Style.Accent()
		for _, b in ipairs(bars) do
			b:SetColorTexture(c[1], c[2], c[3], 1)
		end
	end)
	close:SetScript("OnLeave", function()
		for _, b in ipairs(bars) do
			b:SetColorTexture(0.75, 0.75, 0.75, 1)
		end
	end)
	close:SetScript("OnClick", function()
		frame:Hide()
	end)
	return bar
end

-- A window in the look you're wearing, with titleText and closeButton.
function Style.NewWindow(name, parent, title)
	if Style.look == "forever" then
		local ok, frame = pcall(CreateFrame, "Frame", name, parent, "DefaultPanelTemplate")
		local text = ok and frame.TitleContainer and frame.TitleContainer.TitleText
		if text then
			text:SetText(title)
			local close = CreateFrame("Button", nil, frame, "UIPanelCloseButtonDefaultAnchors")
			frame.titleText, frame.closeButton = text, close
			return frame
		end
	end
	local frame = CreateFrame("Frame", name, parent)
	Style.Window(frame, title)
	return frame
end

-- For what stands in a window's title bar: the game's border is drawn over everything else in the window.
function Style.OnTitle(frame)
	if Style.look == "forever" then
		frame:SetFrameLevel(520)
	end
end

-- A flat button: grey, lighter under the mouse, darker while pressed.
function Style.Button(button, size)
	Style.Fade(button)
	local back = Style.Flat(button, C.button, C.edge)
	local hover = button:CreateTexture(nil, "HIGHLIGHT")
	hover:SetAllPoints(back)
	hover:SetColorTexture(1, 1, 1, 0.08)
	button:HookScript("OnMouseDown", function(self)
		if self:IsEnabled() then
			back:SetColorTexture(C.pressed[1], C.pressed[2], C.pressed[3], 1)
		end
	end)
	button:HookScript("OnMouseUp", function()
		back:SetColorTexture(C.button[1], C.button[2], C.button[3], 1)
	end)
	local on, off = Style.ButtonFonts(size or Style.BODY)
	button:SetNormalFontObject(on)
	button:SetHighlightFontObject(on)
	button:SetDisabledFontObject(off)
	if button.SetPushedTextOffset then
		button:SetPushedTextOffset(0, 0)
	end
	button.back = back
	return back
end

-- A new flat button with a label.
function Style.NewButton(parent, text, width, height, size, name)
	local game = Style.look == "forever"
	local b = CreateFrame("Button", name, parent, game and "UIPanelButtonTemplate" or nil)
	b:SetSize(width, height or 24)
	if game then
		local on, off, gold = Style.ButtonFonts(size or Style.BODY)
		b:SetNormalFontObject(gold)
		b:SetHighlightFontObject(on)
		b:SetDisabledFontObject(off)
	elseif Hook("Button", b) then
		local on, off = Style.ButtonFonts(size or Style.BODY)
		b:SetNormalFontObject(on)
		b:SetHighlightFontObject(on)
		b:SetDisabledFontObject(off)
	else
		Style.Button(b, size)
	end
	b:SetText(text)
	return b
end

-- A button that can carry a colour: "go", "quiet" or "warn" (Style.Tint), "on" for the picked one of a few, or nil
-- for grey. A window has one "go" button at most: the next thing to do.
function Style.GoButton(parent, w, h, size)
	local b = Style.NewButton(parent, " ", w, h, size) -- some text, so the game makes its label now
	local game = Style.look == "forever" -- its red button has no colours, only a light for the picked one
	if not game then
		b.tint = Fill(b, "BACKGROUND", 1, { 1, 1, 1, 1 }) -- over EllesmereUI's fill, which is at 0
		b.tint:SetAllPoints(b.back or b)
		b.tint:Hide()
	end
	function b:Look(kind, text, enabled)
		local fill, small
		if kind == "on" then
			fill = C.on
		elseif kind then
			fill, small = Style.Tint(kind)
		end
		if game then
			local on, _, gold = Style.ButtonFonts(size or Style.BODY)
			self:SetNormalFontObject(kind == "on" and on or gold)
			self[kind == "on" and "LockHighlight" or "UnlockHighlight"](self)
		else
			if fill then
				self.tint:SetColorTexture(fill[1], fill[2], fill[3], 1)
			end
			self.tint:SetShown(fill ~= nil)
		end
		if self.sub then
			small = small or C.muted
			self.sub:SetTextColor(small[1], small[2], small[3])
		end
		self.look = kind
		if self:GetText() ~= text then
			self:SetText(text)
		end
		self.on = enabled and true or false
		if self.SetEnabled then
			self:SetEnabled(self.on)
		end
	end
	return b
end

-- A button that's only its words, for what you seldom need: grey, white under the mouse.
function Style.Link(parent, text, size)
	local b = CreateFrame("Button", nil, parent)
	local on, off = Style.ButtonFonts(size or Style.SMALL)
	b:SetNormalFontObject(off)
	b:SetHighlightFontObject(on)
	b:SetDisabledFontObject(off)
	b:SetText(text)
	local label = b:GetFontString()
	b:SetSize((label and label:GetStringWidth() or 48) + 8, 20)
	return b
end

-- A tick box with a label to its right; clicking the label ticks it too.
function Style.Check(parent, label, onChange)
	local check = CreateFrame("CheckButton", nil, parent)
	check:SetSize(16, 16)
	local game = Style.look == "forever"
	local box = not game and Style.Flat(check, C.input, C.control) -- EllesmereUI's box needs a bigger tick box than ours
	check:SetCheckedTexture(game and "Interface\\Buttons\\UI-CheckBox-Check" or WHITE)
	local mark = check:GetCheckedTexture()
	if game then
		check:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
		check:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
		check:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
		for _, t in ipairs({ mark or false, check:GetNormalTexture() or false, check:GetPushedTexture() or false, check:GetHighlightTexture() or false }) do
			if t then -- the art has a wide empty edge
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", -5, 5)
				t:SetPoint("BOTTOMRIGHT", 5, -5)
			end
		end
	elseif mark then
		local a = Style.Accent()
		mark:SetVertexColor(a[1], a[2], a[3], 1)
		mark:ClearAllPoints()
		mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
		mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
	end
	local glow
	if not game then
		check:SetHighlightTexture(WHITE)
		glow = check:GetHighlightTexture()
	end
	if glow then
		glow:SetVertexColor(1, 1, 1, 0.12)
		glow:ClearAllPoints()
		glow:SetAllPoints(box)
	end
	local text = Style.Text(check)
	text:SetPoint("LEFT", check, "RIGHT", 8, 0)
	text:SetText(label)
	check.label = text
	check:SetHitRectInsets(0, -(text:GetStringWidth() + 8), 0, 0)
	check:SetScript("OnClick", function(self)
		if onChange then
			onChange(self:GetChecked() and true or false)
		end
	end)
	return check
end

-- The game's input box, in its nine pieces so it fits any size.
local function GameBox(frame)
	local path, px = "Interface\\Common\\Common-Input-Border-", 8
	for _, row in ipairs({ "T", "", "B" }) do
		for _, side in ipairs({ "L", "", "R" }) do
			local t = frame:CreateTexture(nil, "BACKGROUND")
			t:SetTexture(path .. (row == "" and side == "" and "M" or row .. side))
			t:SetPoint("LEFT", frame, side == "R" and "RIGHT" or "LEFT", side == "R" and -px or side == "" and px or 0, 0)
			t:SetPoint("RIGHT", frame, side == "L" and "LEFT" or "RIGHT", side == "L" and px or side == "" and -px or 0, 0)
			t:SetPoint("TOP", frame, row == "B" and "BOTTOM" or "TOP", 0, row == "B" and px or row == "" and -px or 0)
			t:SetPoint("BOTTOM", frame, row == "T" and "TOP" or "BOTTOM", 0, row == "T" and -px or row == "" and px or 0)
		end
	end
end

-- A one-line input box. onCommit(text) runs on Enter and when it loses focus.
function Style.Input(parent, width, height, onCommit)
	local box = CreateFrame("EditBox", nil, parent)
	box:SetSize(width, height or 20)
	box:SetAutoFocus(false)
	box:SetFontObject((Style.ButtonFonts(Style.BODY)))
	box:SetTextInsets(6, 6, 0, 0)
	if Style.look == "forever" then
		GameBox(box)
	else
		Style.Flat(box, C.input, C.control)
	end
	box:SetScript("OnEscapePressed", function(self)
		self.cancelled = true
		self:ClearFocus()
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEditFocusLost", function(self)
		local cancelled = self.cancelled
		self.cancelled = nil
		if onCommit and not cancelled then
			onCommit(self:GetText() or "", self)
		elseif self.revert then
			self:revert()
		end
	end)
	return box
end

-- A small heading in the accent colour.
function Style.Heading(parent, text)
	local a = Style.Accent()
	local fs = Style.Text(parent, Style.SMALL, a)
	fs:SetText(text)
	return fs
end

-- Frame strata n steps above the given frame's, for things that must stay on top of it.
function Style.Above(frame, steps)
	local stratas = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG" }
	local current = frame and frame.GetFrameStrata and frame:GetFrameStrata()
	for index, name in ipairs(stratas) do
		if name == current then
			return stratas[math.min(index + (steps or 1), #stratas)]
		end
	end
	return "DIALOG"
end
