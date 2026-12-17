-- The always-on HUD: Tickets, income, backpack meter, side menu, DIG / Surface / Auto buttons,
-- cave-in banner, toasts and the onboarding tip. Built for thumbs first: big targets, safe area.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local Gui = require(script.Parent.Gui)

local player = Players.LocalPlayer
local C = Gui.Colors

local Hud = {}
Hud.OnMenu = function(_name: string) end
Hud.OnDigPressed = function(_down: boolean) end
Hud.OnSurface = function() end
Hud.OnAutoToggle = function(_on: boolean) end

local screen: ScreenGui
local ticketsLabel: TextLabel
local incomeLabel: TextLabel
local backpackFill: Frame
local backpackLabel: TextLabel
local toastList: Frame
local tipLabel: TextLabel
local caveBanner: Frame
local caveLabel: TextLabel
local nextCaveLabel: TextLabel
local digButton: TextButton
local surfaceButton: TextButton
local autoButton: TextButton
local finderLabel: TextLabel
local autoOn = false
local shownTickets = 0
local caveMode = "Idle"
local caveEndsAt = 0

local function pill(parent: Instance, name: string, size: UDim2, pos: UDim2, anchor: Vector2, color: Color3): Frame
	local f = Gui.new("Frame", {
		Name = name, Size = size, Position = pos, AnchorPoint = anchor,
		BackgroundColor3 = color, Parent = parent,
	})
	Gui.corner(f, 18)
	Gui.stroke(f, C.DarkBrown, 3)
	return f
end

function Hud.Build(): ScreenGui
	screen = Gui.new("ScreenGui", {
		Name = "MoleyHud", ResetOnSpawn = false, IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

	-- Tickets (top centre)
	local tickets = pill(screen, "Tickets", UDim2.new(0.24, 0, 0, 50), UDim2.new(0.5, 0, 0, 6), Vector2.new(0.5, 0), C.Gold)
	Gui.new("UISizeConstraint", { MinSize = Vector2.new(180, 44), MaxSize = Vector2.new(280, 56), Parent = tickets })
	Gui.label({ Name = "Icon", Text = "TIX", Size = UDim2.new(0, 42, 0.56, 0), Position = UDim2.new(0, 10, 0.22, 0), TextColor3 = C.DarkBrown, MaxTextSize = 22, Parent = tickets })
	ticketsLabel = Gui.label({ Name = "Amount", Text = "0", Size = UDim2.new(1, -64, 0.62, 0), Position = UDim2.new(0, 56, 0.06, 0), TextXAlignment = Enum.TextXAlignment.Left, Parent = tickets })
	Gui.textStroke(ticketsLabel, 2)
	incomeLabel = Gui.label({ Name = "Income", Text = "+0 / sec", Size = UDim2.new(1, -64, 0.32, 0), Position = UDim2.new(0, 56, 0.64, 0), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.DarkBrown, Parent = tickets })

	-- Backpack meter (top left, under the Roblox buttons)
	local pack = pill(screen, "Backpack", UDim2.fromOffset(190, 40), UDim2.new(0, 10, 0, 58), Vector2.zero, C.Brown)
	local bar = Gui.new("Frame", { Name = "Bar", Size = UDim2.new(1, -12, 1, -12), Position = UDim2.fromOffset(6, 6), BackgroundColor3 = C.DarkBrown, Parent = pack })
	Gui.corner(bar, 12)
	backpackFill = Gui.new("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.Green, Parent = bar })
	Gui.corner(backpackFill, 12)
	backpackLabel = Gui.label({ Name = "Text", Text = "Backpack 0/4", Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = bar })
	Gui.textStroke(backpackLabel, 1.5)
	finderLabel = Gui.label({ Name = "Finder", Text = "", Size = UDim2.fromOffset(190, 22), Position = UDim2.new(0, 10, 0, 100), TextColor3 = C.Gold, Visible = false, Parent = screen })
	Gui.textStroke(finderLabel, 1.5)

	-- Side menu (left middle)
	local menu = Gui.new("Frame", { Name = "Menu", Size = UDim2.new(0, 92, 1, -200), Position = UDim2.new(0, 10, 0, 128), BackgroundTransparency = 1, Parent = screen })
	Gui.new("UISizeConstraint", { MaxSize = Vector2.new(92, 300), Parent = menu })
	Gui.new("UIListLayout", { Padding = UDim.new(0.025, 0), SortOrder = Enum.SortOrder.LayoutOrder, Parent = menu })
	local items = {
		{ "Museum", C.Teal }, { "Shop", C.Orange }, { "Odds", C.Blue }, { "Store", C.Green }, { "Moley", C.Purple },
	}
	for i, item in items do
		Gui.button({ Name = item[1], Text = item[1], Size = UDim2.new(1, 0, 0.18, 0), Color = item[2], LayoutOrder = i, MaxTextSize = 26, Parent = menu }, function()
			Hud.OnMenu(item[1])
		end)
	end

	-- Action buttons (bottom right). DIG is shown on touch screens; PC clicks blocks directly.
	digButton = Gui.button({ Name = "Dig", Text = "DIG", Size = UDim2.fromOffset(108, 108), Position = UDim2.new(1, -18, 1, -150), AnchorPoint = Vector2.new(1, 1), Color = C.Orange, Radius = 54, MaxTextSize = 40, Parent = screen }, function() end)
	digButton.Visible = touch
	digButton.MouseButton1Down:Connect(function()
		Hud.OnDigPressed(true)
	end)
	digButton.MouseButton1Up:Connect(function()
		Hud.OnDigPressed(false)
	end)
	digButton.MouseLeave:Connect(function()
		Hud.OnDigPressed(false)
	end)
	surfaceButton = Gui.button({ Name = "Surface", Text = "Back up", Size = UDim2.fromOffset(120, 50), Position = UDim2.new(1, -18, 1, -268), AnchorPoint = Vector2.new(1, 1), Color = C.Teal, Parent = screen }, function()
		Hud.OnSurface()
	end)
	surfaceButton.Visible = false
	autoButton = Gui.button({ Name = "Auto", Text = "Auto: OFF", Size = UDim2.fromOffset(120, 46), Position = UDim2.new(1, -18, 1, -326), AnchorPoint = Vector2.new(1, 1), Color = C.Purple, Parent = screen }, function()
		autoOn = not autoOn
		autoButton.Text = if autoOn then "Auto: ON" else "Auto: OFF"
		autoButton.BackgroundColor3 = if autoOn then C.Green else C.Purple
		Hud.OnAutoToggle(autoOn)
	end)
	autoButton.Visible = false

	-- Cave-in banner
	caveBanner = pill(screen, "CaveIn", UDim2.new(0.5, 0, 0, 46), UDim2.new(0.5, 0, 0, 64), Vector2.new(0.5, 0), C.Red)
	Gui.new("UISizeConstraint", { MinSize = Vector2.new(240, 40), MaxSize = Vector2.new(520, 56), Parent = caveBanner })
	caveLabel = Gui.label({ Name = "Text", Text = "", Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4), Parent = caveBanner })
	Gui.textStroke(caveLabel, 2)
	caveBanner.Visible = false
	nextCaveLabel = Gui.label({ Name = "NextCaveIn", Text = "", Size = UDim2.fromOffset(220, 20), Position = UDim2.new(0.5, 0, 0, 62), AnchorPoint = Vector2.new(0.5, 0), TextColor3 = C.Cream, MaxTextSize = 18, Parent = screen })
	Gui.textStroke(nextCaveLabel, 1.5)

	-- Toasts (stack under the banner)
	toastList = Gui.new("Frame", { Name = "Toasts", Size = UDim2.new(0.6, 0, 0, 200), Position = UDim2.new(0.5, 0, 0, 118), AnchorPoint = Vector2.new(0.5, 0), BackgroundTransparency = 1, Parent = screen })
	Gui.new("UIListLayout", { Padding = UDim.new(0, 6), HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, Parent = toastList })

	-- Onboarding tip (bottom centre)
	local tip = pill(screen, "Tip", UDim2.new(0.46, 0, 0, 40), UDim2.new(0.5, 0, 1, -84), Vector2.new(0.5, 1), C.Cream)
	Gui.new("UISizeConstraint", { MinSize = Vector2.new(220, 36), MaxSize = Vector2.new(560, 50), Parent = tip })
	tipLabel = Gui.label({ Name = "Text", Text = "", Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4), TextColor3 = C.DarkBrown, Parent = tip })

	player:GetAttributeChangedSignal("Tickets"):Connect(Hud.UpdateTickets)
	player:GetAttributeChangedSignal("Income"):Connect(Hud.UpdateTickets)
	player:GetAttributeChangedSignal("BackpackCount"):Connect(Hud.UpdateBackpack)
	player:GetAttributeChangedSignal("BackpackCapacity"):Connect(Hud.UpdateBackpack)
	Hud.UpdateTickets()
	Hud.UpdateBackpack()
	return screen
end

function Hud.Screen(): ScreenGui
	return screen
end

function Hud.UpdateTickets()
	local target = (player:GetAttribute("Tickets") or 0) :: number
	local income = (player:GetAttribute("Income") or 0) :: number
	incomeLabel.Text = "+" .. Util.FormatNumber(income) .. " / sec"
	local from = shownTickets
	shownTickets = target
	if math.abs(target - from) < 1 then
		ticketsLabel.Text = Util.FormatNumber(target)
		return
	end
	-- count up quickly so income feels alive
	local value = Instance.new("NumberValue")
	value.Value = from
	value.Changed:Connect(function(v)
		ticketsLabel.Text = Util.FormatNumber(v)
	end)
	local t = TweenService:Create(value, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { Value = target })
	t.Completed:Connect(function()
		value:Destroy()
	end)
	t:Play()
end

function Hud.UpdateBackpack()
	local n = (player:GetAttribute("BackpackCount") or 0) :: number
	local cap = (player:GetAttribute("BackpackCapacity") or 4) :: number
	backpackLabel.Text = if n >= cap then "BACKPACK FULL " .. n .. "/" .. cap else "Backpack " .. n .. "/" .. cap
	TweenService:Create(backpackFill, TweenInfo.new(0.2), { Size = UDim2.fromScale(math.clamp(n / math.max(cap, 1), 0, 1), 1) }):Play()
	backpackFill.BackgroundColor3 = if n >= cap then C.Red elseif n / cap > 0.7 then C.Orange else C.Green
end

function Hud.SetInPit(inPit: boolean)
	surfaceButton.Visible = inPit
end

function Hud.SetAutoAvailable(available: boolean)
	autoButton.Visible = available
	if not available and autoOn then
		autoOn = false
		Hud.OnAutoToggle(false)
	end
end

function Hud.SetTip(text: string)
	if tipLabel.Text ~= text then
		tipLabel.Text = text
		local tip = tipLabel.Parent :: Frame
		tip.Visible = text ~= ""
		if text ~= "" then
			Gui.pop(tip)
		end
	end
end

local TOAST_COLORS = { info = C.Brown, warn = C.Red, great = C.Green }

function Hud.Toast(text: string, kind: string?)
	local color = TOAST_COLORS[kind or "info"] or C.Brown
	local t = pill(toastList, "Toast", UDim2.new(1, 0, 0, 40), UDim2.new(), Vector2.zero, color)
	t.LayoutOrder = math.floor(os.clock() * 100) % 2000000000
	local l = Gui.label({ Text = text, Size = UDim2.new(1, -16, 1, -8), Position = UDim2.fromOffset(8, 4), MaxTextSize = 24, Parent = t })
	Gui.textStroke(l, 1.5)
	Gui.pop(t)
	local toasts = {}
	for _, c in toastList:GetChildren() do
		if c:IsA("Frame") then
			table.insert(toasts, c)
		end
	end
	if #toasts > 3 then
		table.sort(toasts, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		toasts[1]:Destroy()
	end
	task.delay(3.5, function()
		if t.Parent then
			TweenService:Create(t, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			TweenService:Create(l, TweenInfo.new(0.3), { TextTransparency = 1 }):Play()
			task.wait(0.3)
			t:Destroy()
		end
	end)
end

function Hud.CaveIn(mode: string, seconds: number)
	caveMode = mode
	caveEndsAt = os.clock() + seconds
	caveBanner.Visible = mode == "Warning" or mode == "Exposed" or mode == "Collapse"
	caveBanner.BackgroundColor3 = if mode == "Exposed" then C.Gold else C.Red
	if caveBanner.Visible then
		Gui.pop(caveBanner)
	end
end

-- Runs every frame-ish from the client main loop.
function Hud.Tick()
	local root = Workspace:FindFirstChild("MoleyMuseum")
	if caveMode == "Warning" then
		caveLabel.Text = "CAVE-IN IN " .. math.max(0, math.ceil(caveEndsAt - os.clock())) .. "!  GET OUT OF THE PIT!"
	elseif caveMode == "Collapse" then
		caveLabel.Text = "CAVE-IN!"
	elseif caveMode == "Exposed" then
		caveLabel.Text = "GLOWING FOSSILS EXPOSED!  " .. Util.FormatTime(caveEndsAt - os.clock())
	end
	local nextAt = root and root:GetAttribute("NextCaveIn")
	if type(nextAt) == "number" and caveMode == "Idle" then
		nextCaveLabel.Text = "Next cave-in " .. Util.FormatTime(nextAt - Workspace:GetServerTimeNow())
	else
		nextCaveLabel.Text = ""
	end
	local finderUntil = (player:GetAttribute("FinderUntil") or 0) :: number
	local left = finderUntil - os.time()
	finderLabel.Visible = left > 0
	if left > 0 then
		finderLabel.Text = "Fossil Finder " .. Util.FormatTime(left)
	end
end

local _ = Config
return Hud
