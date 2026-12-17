-- Grand Reopening (prestige), the companion toggle, the shopkeeper Moley and the world prompts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local MoleyRig = require(Shared:WaitForChild("MoleyRig"))

local DataService = require(script.Parent.DataService)
local Remotes = require(script.Parent.Remotes)
local PlotService = require(script.Parent.PlotService)
local InventoryService = require(script.Parent.InventoryService)
local DigService = require(script.Parent.DigService)

local ProgressionService = {}

function ProgressionService.Prestige(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local cost = Config.PrestigeCost(data.Prestige)
	if data.Tickets < cost then
		Remotes.Toast(player, "Grand Reopening needs " .. cost .. " Tickets.", "warn")
		return
	end
	data.Prestige += 1
	data.Tickets = 0
	data.Shovel = 1
	DataService.MarkDirty(player)
	local plot = PlotService.GetPlot(player)
	if plot then
		PlotService.ApplyTheme(plot, data.Prestige)
	end
	player:SetAttribute("Prestige", data.Prestige)
	DigService.GiveShovel(player)
	local theme = Config.ThemeForLevel(data.Prestige)
	Remotes.Fire("Effect", player, "Prestige", { Level = data.Prestige, Theme = theme.Name })
	Remotes.Toast(player, string.format("GRAND REOPENING! Income x%.1f forever. New theme: %s", 1 + data.Prestige * Config.Prestige.MultiplierPerLevel, theme.Name), "great")
	InventoryService.SendState(player)
end

function ProgressionService.EquipCompanion(player: Player, on: any)
	local data = DataService.Get(player)
	if not data or type(on) ~= "boolean" then
		return
	end
	data.Companion = on
	player:SetAttribute("Companion", on)
	DataService.MarkDirty(player)
	InventoryService.SendState(player)
end

local function prompt(parent: BasePart, action: string, object: string, key: Enum.KeyCode): ProximityPrompt
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = action
	pp.ObjectText = object
	pp.KeyboardKeyCode = key
	pp.HoldDuration = 0
	pp.MaxActivationDistance = 12
	pp.RequiresLineOfSight = false
	pp.Parent = parent
	return pp
end

function ProgressionService.SetupWorld()
	local root = Workspace:WaitForChild("MoleyMuseum")
	-- Shopkeeper Moley behind the counter
	local shop = root:WaitForChild("ShovelShop")
	local spot = shop:FindFirstChild("ShopkeeperSpot", true) :: BasePart?
	if spot and not shop:FindFirstChild("ShopkeeperMoley") then
		local moley = MoleyRig.Build(1.15)
		moley.Name = "ShopkeeperMoley"
		local feet = spot.CFrame * CFrame.new(0, -spot.Size.Y / 2, 0)
		-- spot faces the same way as the shop; Moley looks out over the counter (-Z of the shop)
		moley:PivotTo(feet * CFrame.new(0, (moley:GetAttribute("FeetOffset") or 0) :: number, 0))
		moley.Parent = shop
		local head = moley:FindFirstChild("Helmet") :: BasePart?
		if head then
			local gui = Instance.new("BillboardGui")
			gui.Name = "NameTag"
			gui.Size = UDim2.fromOffset(160, 40)
			gui.StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0)
			gui.MaxDistance = 90
			gui.AlwaysOnTop = false
			gui.Parent = head
			local t = Instance.new("TextLabel")
			t.Size = UDim2.fromScale(1, 1)
			t.BackgroundTransparency = 1
			t.Text = "Moley the Shopkeeper"
			t.Font = Enum.Font.FredokaOne
			t.TextScaled = true
			t.TextColor3 = Color3.fromRGB(255, 240, 200)
			t.TextStrokeTransparency = 0.3
			t.Parent = gui
		end
	end
	local shopPoint = shop:FindFirstChild("InteractPoint", true) :: BasePart?
	if shopPoint and not shopPoint:FindFirstChildOfClass("ProximityPrompt") then
		prompt(shopPoint, "Shop", "Moley's Shovel Shop", Enum.KeyCode.E).Triggered:Connect(function(player)
			Remotes.Fire("OpenPanel", player, "Shop")
		end)
	end
	local cleaner = root:WaitForChild("CleaningTable")
	local cleanPoint = cleaner:FindFirstChild("InteractPoint", true) :: BasePart?
	if cleanPoint and not cleanPoint:FindFirstChildOfClass("ProximityPrompt") then
		prompt(cleanPoint, "Clean Fossils", "Cleaning Table", Enum.KeyCode.E).Triggered:Connect(function(player)
			InventoryService.Clean(player)
		end)
	end
end

function ProgressionService.Init()
	Remotes.On("Prestige", ProgressionService.Prestige)
	Remotes.On("EquipCompanion", ProgressionService.EquipCompanion)
	Remotes.On("Surface", function(player)
		DigService.SendToSurface(player)
	end)
	ProgressionService.SetupWorld()
end

local _ = Players
return ProgressionService
