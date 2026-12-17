-- Modal panels: Museum (vault, display, sets, Grand Reopening), Shop, Odds, Store (Robux), Moley,
-- and the rarity reveal popup. Every action is a request; the server decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local Monetization = require(Shared:WaitForChild("Monetization"))
local Gui = require(script.Parent.Gui)

local player = Players.LocalPlayer
local C = Gui.Colors
local remotes = ReplicatedStorage:WaitForChild("MoleyRemotes")

local Panels = {}
Panels.State = nil :: any
Panels.OnReveal = function(_fossil: any) end

local screen: ScreenGui
local window: Frame
local titleLabel: TextLabel
local body: ScrollingFrame
local current: string? = nil
local revealFrame: Frame

local function rarityColor(name: string): Color3
	local r = Config.Rarities[Config.RarityIndex[name] or 1]
	return r.Color
end

local function fire(name: string, ...: any)
	remotes:WaitForChild(name):FireServer(...)
end

------------------------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------------------------
function Panels.Build(parent: ScreenGui)
	screen = parent
	window = Gui.new("Frame", {
		Name = "Panel", Size = UDim2.fromScale(0.62, 0.74), Position = UDim2.fromScale(0.5, 0.52),
		AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = C.Paper, Visible = false, ZIndex = 10, Parent = screen,
	})
	Gui.new("UISizeConstraint", { MinSize = Vector2.new(300, 260), MaxSize = Vector2.new(760, 560), Parent = window })
	Gui.corner(window, 20)
	Gui.stroke(window, C.DarkBrown, 4)
	local header = Gui.new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, 52), BackgroundColor3 = C.Brown, ZIndex = 10, Parent = window })
	Gui.corner(header, 20)
	titleLabel = Gui.label({ Name = "Title", Size = UDim2.new(1, -120, 1, -10), Position = UDim2.fromOffset(16, 5), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, Parent = header })
	Gui.textStroke(titleLabel, 2)
	Gui.button({ Name = "Close", Text = "X", Size = UDim2.fromOffset(44, 40), Position = UDim2.new(1, -8, 0, 6), AnchorPoint = Vector2.new(1, 0), Color = C.Red, ZIndex = 12, Parent = header }, function()
		Panels.Close()
	end)
	body = Gui.new("ScrollingFrame", {
		Name = "Body", Size = UDim2.new(1, -20, 1, -64), Position = UDim2.fromOffset(10, 58),
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 8, ScrollBarImageColor3 = C.Brown,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ZIndex = 10, Parent = window,
	})
	Gui.new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })

	revealFrame = Gui.new("Frame", {
		Name = "Reveal", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45,
		Visible = false, ZIndex = 30, Parent = screen,
	})
end

function Panels.Close()
	current = nil
	window.Visible = false
end

function Panels.IsOpen(): boolean
	return current ~= nil
end

local order = 0
local function nextOrder(): number
	order += 1
	return order
end

local function section(text: string)
	local l = Gui.label({ Text = text, Size = UDim2.new(1, 0, 0, 30), TextColor3 = C.DarkBrown, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = nextOrder(), ZIndex = 10, MaxTextSize = 26, Parent = body })
	return l
end

local function note(text: string, color: Color3?)
	return Gui.label({ Text = text, Size = UDim2.new(1, 0, 0, 22), TextColor3 = color or C.Brown, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = nextOrder(), ZIndex = 10, MaxTextSize = 18, Parent = body })
end

local function row(height: number, color: Color3?): Frame
	local f = Gui.new("Frame", { Size = UDim2.new(1, -6, 0, height), BackgroundColor3 = color or C.Cream, LayoutOrder = nextOrder(), ZIndex = 10, Parent = body })
	Gui.corner(f, 12)
	Gui.stroke(f, C.Brown, 2)
	return f
end

local function grid(cell: Vector2): Frame
	local f = Gui.new("Frame", { Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder(), ZIndex = 10, Parent = body })
	Gui.new("UIGridLayout", { CellSize = UDim2.fromOffset(cell.X, cell.Y), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	return f
end

------------------------------------------------------------------------------------------
-- Museum
------------------------------------------------------------------------------------------
local function displayedSet(state: any): { [string]: string }
	local byId = {}
	for k, id in state.Displayed do
		byId[id] = k
	end
	return byId
end

local function fossilCard(parent: Instance, f: any, layoutOrder: number, onDisplay: (() -> ())?, onSell: (() -> ())?, onRemove: (() -> ())?)
	local card = Gui.new("Frame", { BackgroundColor3 = C.Cream, LayoutOrder = layoutOrder, ZIndex = 10, Parent = parent })
	Gui.corner(card, 12)
	Gui.stroke(card, rarityColor(f.Rarity), 3)
	local band = Gui.new("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundColor3 = rarityColor(f.Rarity), ZIndex = 10, Parent = card })
	Gui.corner(band, 12)
	local r = Gui.label({ Text = string.upper(f.Rarity), Size = UDim2.new(1, -8, 1, -4), Position = UDim2.fromOffset(4, 2), ZIndex = 11, MaxTextSize = 18, Parent = band })
	Gui.textStroke(r, 1.5)
	Gui.label({ Text = f.Set .. " " .. f.Piece, Size = UDim2.new(1, -8, 0, 22), Position = UDim2.fromOffset(4, 28), TextColor3 = C.DarkBrown, ZIndex = 10, MaxTextSize = 18, Parent = card })
	Gui.label({ Text = "+" .. Util.FormatNumber(Config.FossilIncome(f.Rarity, f.Layer)) .. "/s  (" .. f.Layer .. ")", Size = UDim2.new(1, -8, 0, 18), Position = UDim2.fromOffset(4, 50), TextColor3 = C.Brown, ZIndex = 10, MaxTextSize = 16, Parent = card })
	if onDisplay then
		Gui.button({ Text = "Display", Size = UDim2.new(0.5, -6, 0, 32), Position = UDim2.new(0, 4, 1, -36), Color = C.Teal, ZIndex = 11, MaxTextSize = 18, Parent = card }, onDisplay)
	end
	if onSell then
		local price = Config.FossilIncome(f.Rarity, f.Layer) * Config.SellMultiplier
		Gui.button({ Text = "Sell " .. Util.FormatNumber(price), Size = UDim2.new(0.5, -6, 0, 32), Position = UDim2.new(0.5, 2, 1, -36), Color = C.Orange, ZIndex = 11, MaxTextSize = 18, Parent = card }, onSell)
	end
	if onRemove then
		Gui.button({ Text = "Take down", Size = UDim2.new(1, -8, 0, 32), Position = UDim2.new(0, 4, 1, -36), Color = C.Red, ZIndex = 11, MaxTextSize = 18, Parent = card }, onRemove)
	end
	return card
end

local function buildMuseum(state: any)
	local byId = displayedSet(state)
	local displayedCount = 0
	for _ in state.Displayed do
		displayedCount += 1
	end
	local base, sets, prestige = 0, 1 + #state.CompletedSets * Config.SetIncomeBonus, 1 + state.Prestige * Config.Prestige.MultiplierPerLevel
	section(string.format("Pedestals %d/%d   Income +%s/s", displayedCount, state.PedestalCount, Util.FormatNumber(state.Income)))
	note(string.format("Sets x%.1f   Grand Reopening x%.1f%s", sets, prestige, if state.Passes and state.Passes.TwoXTickets then "   2x Tickets x2" else ""))
	local tele = row(48, C.Paper)
	Gui.button({ Text = "Go to my museum", Size = UDim2.new(0.5, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Color = C.Teal, ZIndex = 11, Parent = tele }, function()
		Panels.GoToMuseum()
	end)
	Gui.button({ Text = "Go to the pit", Size = UDim2.new(0.5, -8, 1, -8), Position = UDim2.new(0.5, 4, 0, 4), Color = C.Orange, ZIndex = 11, Parent = tele }, function()
		Panels.GoToPit()
	end)

	-- on display
	if displayedCount > 0 then
		section("On display")
		local g = grid(Vector2.new(170, 112))
		local keys = {}
		for k in state.Displayed do
			table.insert(keys, tonumber(k) :: number)
		end
		table.sort(keys)
		for _, k in keys do
			local id = state.Displayed[tostring(k)]
			for _, f in state.Vault do
				if f.Id == id then
					fossilCard(g, f, k, nil, nil, function()
						fire("Undisplay", k)
					end)
				end
			end
		end
	end

	-- vault
	local stored = {}
	for _, f in state.Vault do
		if not byId[f.Id] then
			table.insert(stored, f)
		end
	end
	table.sort(stored, function(a, b)
		local ia, ib = Config.FossilIncome(a.Rarity, a.Layer), Config.FossilIncome(b.Rarity, b.Layer)
		return ia > ib
	end)
	section(string.format("Vault %d/%d", #stored, state.VaultCapacity))
	if #stored == 0 then
		note(if #state.BackpackItems > 0 then "Clean your backpack fossils at the Cleaning Table to see them here." else "Dig in the pit to find fossils!")
	else
		local g = grid(Vector2.new(170, 112))
		for i, f in stored do
			fossilCard(g, f, i, function()
				fire("Display", f.Id)
			end, function()
				fire("Sell", f.Id)
			end, nil)
		end
	end

	-- sets
	section("Skeleton sets  (+" .. math.floor(Config.SetIncomeBonus * 100) .. "% income each)")
	local have: { [string]: { [string]: boolean } } = {}
	local onShow: { [string]: { [string]: boolean } } = {}
	for _, f in state.Vault do
		have[f.Set] = have[f.Set] or {}
		have[f.Set][f.Piece] = true
		if byId[f.Id] then
			onShow[f.Set] = onShow[f.Set] or {}
			onShow[f.Set][f.Piece] = true
		end
	end
	for _, set in Config.Sets do
		local done = table.find(state.CompletedSets, set.Name) ~= nil
		local r = row(54, if done then Color3.fromRGB(255, 236, 170) else C.Cream)
		Gui.label({ Text = set.Name .. (if done then "  COMPLETE" else ""), Size = UDim2.new(0.3, 0, 1, -8), Position = UDim2.fromOffset(8, 4), TextColor3 = C.DarkBrown, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, MaxTextSize = 20, Parent = r })
		for i, piece in set.Pieces do
			local shown = onShow[set.Name] and onShow[set.Name][piece]
			local owned = have[set.Name] and have[set.Name][piece]
			local chip = Gui.new("Frame", {
				Size = UDim2.new(0.17, -4, 1, -12), Position = UDim2.new(0.3 + (i - 1) * 0.175, 0, 0, 6),
				BackgroundColor3 = if shown then C.Green elseif owned then C.Gold else Color3.fromRGB(200, 190, 175), ZIndex = 11, Parent = r,
			})
			Gui.corner(chip, 8)
			Gui.label({ Text = piece, Size = UDim2.new(1, -6, 1, -4), Position = UDim2.fromOffset(3, 2), TextColor3 = C.DarkBrown, ZIndex = 12, MaxTextSize = 16, Parent = chip })
		end
	end
	note("Green = on display, gold = in your vault. Any rarity counts.")

	-- Grand Reopening
	section("Grand Reopening")
	local nextTheme = Config.ThemeForLevel(state.Prestige + 1)
	note(string.format("Resets Tickets and shovels. Keeps fossils. Income x%.1f forever, new theme: %s.", 1 + (state.Prestige + 1) * Config.Prestige.MultiplierPerLevel, nextTheme.Name))
	local pr = row(52, C.Paper)
	local can = state.Tickets >= state.PrestigeCost
	local b = Gui.button({ Text = "Grand Reopening (" .. Util.FormatNumber(state.PrestigeCost) .. " Tickets)", Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Color = C.Purple, ZIndex = 11, Parent = pr }, function()
		fire("Prestige")
	end)
	Gui.setEnabled(b, can, C.Purple)
end

------------------------------------------------------------------------------------------
-- Shop
------------------------------------------------------------------------------------------
local function tierList(title: string, list: { any }, owned: number, statText: (any) -> string, remote: string)
	section(title)
	for i, tier in list do
		local r = row(50, if i == owned then Color3.fromRGB(220, 245, 220) else C.Cream)
		Gui.label({ Text = tier.Name, Size = UDim2.new(0.42, 0, 1, -8), Position = UDim2.fromOffset(10, 4), TextColor3 = C.DarkBrown, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, MaxTextSize = 22, Parent = r })
		Gui.label({ Text = statText(tier), Size = UDim2.new(0.25, 0, 1, -8), Position = UDim2.new(0.42, 0, 0, 4), TextColor3 = C.Brown, ZIndex = 11, MaxTextSize = 18, Parent = r })
		if i <= owned then
			Gui.label({ Text = if i == owned then "EQUIPPED" else "OWNED", Size = UDim2.new(0.3, -8, 1, -12), Position = UDim2.new(0.7, 0, 0, 6), TextColor3 = C.Green, ZIndex = 11, MaxTextSize = 20, Parent = r })
		elseif i == owned + 1 then
			local b = Gui.button({ Text = Util.FormatNumber(tier.Price) .. " Tickets", Size = UDim2.new(0.3, -8, 1, -10), Position = UDim2.new(0.7, 0, 0, 5), Color = C.Green, ZIndex = 11, MaxTextSize = 20, Parent = r }, function()
				fire(remote, i)
			end)
			Gui.setEnabled(b, Panels.State.Tickets >= tier.Price)
		else
			Gui.label({ Text = Util.FormatNumber(tier.Price), Size = UDim2.new(0.3, -8, 1, -12), Position = UDim2.new(0.7, 0, 0, 6), TextColor3 = Color3.fromRGB(150, 140, 130), ZIndex = 11, MaxTextSize = 20, Parent = r })
		end
	end
end

local function buildShop(state: any)
	note("Moley says: better shovels break blocks faster, bigger bags carry more fossils!")
	tierList("Shovels", Config.Shovels, state.Shovel, function(t)
		return "Power " .. t.Power
	end, "BuyShovel")
	tierList("Backpacks", Config.Backpacks, state.Backpack, function(t)
		return t.Capacity .. " fossils"
	end, "BuyBackpack")
end

------------------------------------------------------------------------------------------
-- Odds (shown to every player)
------------------------------------------------------------------------------------------
local function buildOdds(_state: any)
	note("Chance of each rarity when a block drops a fossil. Deeper layers are better!")
	local function oddsRow(name: string, weights: { number }, extra: string?)
		local r = row(46)
		Gui.label({ Text = name, Size = UDim2.new(0.22, 0, 1, -8), Position = UDim2.fromOffset(8, 4), TextColor3 = C.DarkBrown, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, MaxTextSize = 20, Parent = r })
		for i, w in weights do
			local cell = Gui.new("Frame", { Size = UDim2.new(0.125, -4, 1, -10), Position = UDim2.new(0.22 + (i - 1) * 0.13, 0, 0, 5), BackgroundColor3 = Config.Rarities[i].Color, ZIndex = 11, Parent = r })
			Gui.corner(cell, 8)
			local l = Gui.label({ Text = (if w == 0 then "-" else tostring(w) .. "%"), Size = UDim2.new(1, -4, 1, -4), Position = UDim2.fromOffset(2, 2), ZIndex = 12, MaxTextSize = 18, Parent = cell })
			Gui.textStroke(l, 1.2)
		end
		if extra then
			note(extra)
		end
	end
	local header = row(40, C.Paper)
	for i, r in Config.Rarities do
		local l = Gui.label({ Text = r.Name, Size = UDim2.new(0.125, -4, 1, -8), Position = UDim2.new(0.22 + (i - 1) * 0.13, 0, 0, 4), TextColor3 = r.Color, ZIndex = 11, MaxTextSize = 16, Parent = header })
		Gui.textStroke(l, 1.2)
	end
	for _, layer in Config.Layers do
		oddsRow(layer.Name, Config.RarityOdds[layer.Name], string.format("   %s: %d%% of blocks hold a fossil, value x%d", layer.Name, math.floor(layer.DropChance * 100 + 0.5), layer.Value))
	end
	oddsRow("Cave-in", Config.CaveInOdds, "   Glowing cave-in blocks always hold a fossil.")
	note("Fossil Finder doubles the chance that a block holds a fossil. It never changes rarity odds.")
	note("Your very first fossil is always Rare. Moley's welcome gift!", C.Teal)
end

------------------------------------------------------------------------------------------
-- Store (Robux). The server refuses prompts in the first five minutes.
------------------------------------------------------------------------------------------
local function buildStore(state: any)
	if not state.CanPrompt then
		note("The Robux store opens after your first 5 minutes. Enjoy the dig!", C.Teal)
	end
	section("Game passes")
	for key, pass in Monetization.GamePasses do
		local ownedPass = state.Passes and state.Passes[key]
		local r = row(64)
		Gui.label({ Text = pass.Name, Size = UDim2.new(0.6, 0, 0, 28), Position = UDim2.fromOffset(10, 4), TextColor3 = C.DarkBrown, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, MaxTextSize = 22, Parent = r })
		Gui.label({ Text = pass.Description, Size = UDim2.new(0.66, 0, 0, 24), Position = UDim2.fromOffset(10, 34), TextColor3 = C.Brown, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, MaxTextSize = 16, Parent = r })
		if ownedPass then
			Gui.label({ Text = "OWNED", Size = UDim2.new(0.3, -10, 1, -16), Position = UDim2.new(0.7, 0, 0, 8), TextColor3 = C.Green, ZIndex = 11, Parent = r })
		else
			local b = Gui.button({ Text = "R$ " .. pass.Price, Size = UDim2.new(0.3, -10, 1, -16), Position = UDim2.new(0.7, 0, 0, 8), Color = C.Green, ZIndex = 11, Parent = r }, function()
				fire("BuyProduct", "Pass", key)
			end)
			Gui.setEnabled(b, state.CanPrompt)
		end
	end
	section("Boosts")
	for key, product in Monetization.Products do
		local r = row(52)
		Gui.label({ Text = product.Name, Size = UDim2.new(0.66, 0, 1, -8), Position = UDim2.fromOffset(10, 4), TextColor3 = C.DarkBrown, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, MaxTextSize = 22, Parent = r })
		local b = Gui.button({ Text = "R$ " .. product.Price, Size = UDim2.new(0.3, -10, 1, -12), Position = UDim2.new(0.7, 0, 0, 6), Color = C.Orange, ZIndex = 11, Parent = r }, function()
			fire("BuyProduct", "Product", key)
		end)
		Gui.setEnabled(b, state.CanPrompt, C.Orange)
	end
end

------------------------------------------------------------------------------------------
-- Moley (companion)
------------------------------------------------------------------------------------------
local function buildMoley(state: any)
	note("Moley the mole runs this museum. Take a little Moley along on your dig!")
	local r = row(56, C.Paper)
	local on = state.Companion
	Gui.button({ Text = if on then "Send Moley home" else "Bring Moley along", Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Color = if on then C.Red else C.Purple, ZIndex = 11, Parent = r }, function()
		fire("EquipCompanion", not on)
	end)
	section("Your stats")
	note("Blocks dug: " .. Util.FormatNumber(state.Stats.Blocks))
	note("Fossils found: " .. Util.FormatNumber(state.Stats.Fossils))
	note("Fossils cleaned: " .. Util.FormatNumber(state.Stats.Cleaned))
	note("Tickets earned: " .. Util.FormatNumber(state.TotalTickets))
	note("Time played: " .. Util.FormatTime(state.Playtime))
	if not state.Saving then
		note("Saving is off in this session (Studio without API access).", C.Red)
	end
end

local BUILDERS = { Museum = buildMuseum, Shop = buildShop, Odds = buildOdds, Store = buildStore, Moley = buildMoley }
local TITLES = { Museum = "My Museum", Shop = "Moley's Shovel Shop", Odds = "Drop Odds", Store = "Robux Store", Moley = "Moley" }

function Panels.Open(name: string)
	if not BUILDERS[name] then
		return
	end
	if current == name and window.Visible then
		Panels.Close()
		return
	end
	current = name
	Panels.Render()
	window.Visible = true
	Gui.pop(window)
end

function Panels.Render()
	if not current or not Panels.State then
		return
	end
	local y = body.CanvasPosition
	Gui.clear(body)
	order = 0
	titleLabel.Text = TITLES[current]
	BUILDERS[current](Panels.State)
	body.CanvasPosition = y
end

------------------------------------------------------------------------------------------
-- Travel (client moves its own character; the server never trusts position for rewards
-- beyond range checks)
------------------------------------------------------------------------------------------
local function teleport(cf: CFrame)
	local character = player.Character
	if character then
		character:PivotTo(cf)
	end
end

function Panels.GoToMuseum()
	local id = player:GetAttribute("PlotId")
	local plots = Workspace.MoleyMuseum:FindFirstChild("MuseumPlots")
	if not plots or not id then
		return
	end
	for _, plot in plots:GetChildren() do
		if plot:GetAttribute("PlotId") == id then
			local entry = plot:FindFirstChild("VisitorEntry", true) :: BasePart?
			local pivot = plot:GetPivot()
			if entry then
				teleport(CFrame.lookAt(entry.Position + Vector3.new(0, 1, 0), Vector3.new(pivot.Position.X, entry.Position.Y + 1, pivot.Position.Z)))
			end
		end
	end
	Panels.Close()
end

function Panels.GoToPit()
	local point = Workspace.MoleyMuseum.DigPit:FindFirstChild("SurfacePoint") :: BasePart?
	if point then
		teleport(CFrame.new(point.Position) * CFrame.Angles(0, math.pi, 0))
	end
	Panels.Close()
end

------------------------------------------------------------------------------------------
-- Rarity reveal: one card per fossil, flipping in order.
------------------------------------------------------------------------------------------
function Panels.Reveal(fossils: { any })
	Gui.clear(revealFrame)
	revealFrame.Visible = true
	local title = Gui.label({ Text = "FOSSILS CLEANED!", Size = UDim2.new(0.8, 0, 0, 54), Position = UDim2.new(0.5, 0, 0.12, 0), AnchorPoint = Vector2.new(0.5, 0), ZIndex = 31, MaxTextSize = 48, Parent = revealFrame })
	Gui.textStroke(title, 3)
	local holder = Gui.new("Frame", { Size = UDim2.new(0.92, 0, 0.5, 0), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, ZIndex = 31, Parent = revealFrame })
	Gui.new("UIGridLayout", { CellSize = UDim2.fromOffset(132, 168), CellPadding = UDim2.fromOffset(10, 10), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, Parent = holder })
	local done = false
	local close = Gui.button({ Text = "Nice!", Size = UDim2.fromOffset(180, 56), Position = UDim2.new(0.5, 0, 0.86, 0), AnchorPoint = Vector2.new(0.5, 0.5), Color = C.Green, ZIndex = 32, Parent = revealFrame }, function()
		done = true
		revealFrame.Visible = false
	end)
	close.Visible = false
	local shown = math.min(#fossils, 12)
	task.spawn(function()
		for i = 1, shown do
			if done then
				return
			end
			local f = fossils[i]
			local color = rarityColor(f.Rarity)
			local card = Gui.new("Frame", { BackgroundColor3 = color, LayoutOrder = i, ZIndex = 31, Parent = holder })
			Gui.corner(card, 14)
			Gui.stroke(card, C.DarkBrown, 4)
			local rl = Gui.label({ Text = string.upper(f.Rarity), Size = UDim2.new(1, -8, 0, 34), Position = UDim2.fromOffset(4, 10), ZIndex = 32, MaxTextSize = 30, Parent = card })
			Gui.textStroke(rl, 2)
			local nl = Gui.label({ Text = f.Set .. "\n" .. f.Piece, Size = UDim2.new(1, -8, 0, 56), Position = UDim2.fromOffset(4, 52), ZIndex = 32, MaxTextSize = 22, Parent = card })
			Gui.textStroke(nl, 1.5)
			local il = Gui.label({ Text = "+" .. Util.FormatNumber(Config.FossilIncome(f.Rarity, f.Layer)) .. "/s", Size = UDim2.new(1, -8, 0, 30), Position = UDim2.new(0, 4, 1, -40), ZIndex = 32, MaxTextSize = 26, Parent = card })
			Gui.textStroke(il, 1.5)
			local scale = Gui.new("UIScale", { Scale = 0.2, Parent = card })
			TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			Panels.OnReveal(f)
			local idx = Config.RarityIndex[f.Rarity] or 1
			task.wait(if idx >= 4 then 0.9 else 0.4)
		end
		if #fossils > shown then
			title.Text = "FOSSILS CLEANED! (+" .. (#fossils - shown) .. " more in your vault)"
		end
		close.Visible = true
		Gui.pop(close)
	end)
end

return Panels
