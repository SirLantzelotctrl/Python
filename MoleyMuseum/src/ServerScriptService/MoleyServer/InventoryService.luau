-- Backpack, cleaning, vault, display, selling and upgrade purchases. All checks happen here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))

local DataService = require(script.Parent.DataService)
local Remotes = require(script.Parent.Remotes)
local PlotService = require(script.Parent.PlotService)

local InventoryService = {}

InventoryService.VaultCapacity = 80
InventoryService.CleanSecondsPerFossil = 0.6

-- Set by Main so state sends include income numbers.
InventoryService.IncomeOf = function(_player: Player): number
	return 0
end
InventoryService.ExtraState = function(_player: Player): { [string]: any }
	return {}
end

local cleaning: { [Player]: boolean } = {}

local function isDisplayed(data: any, id: string): boolean
	for _, v in data.Displayed do
		if v == id then
			return true
		end
	end
	return false
end

local function vaultIndex(data: any, id: string): number?
	for i, f in data.Vault do
		if f.Id == id then
			return i
		end
	end
	return nil
end

-- Uncleaned fossils never reveal their rarity to the client.
local function hidden(f: any)
	return { Id = f.Id, Layer = f.Layer, Set = f.Set, Piece = f.Piece }
end

function InventoryService.SendState(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local backpack = {}
	for _, f in data.BackpackItems do
		table.insert(backpack, hidden(f))
	end
	local state = {
		Tickets = data.Tickets,
		TotalTickets = data.TotalTickets,
		Shovel = data.Shovel,
		Backpack = data.Backpack,
		BackpackItems = backpack,
		Vault = data.Vault,
		VaultCapacity = InventoryService.VaultCapacity,
		Displayed = data.Displayed,
		PedestalCount = PlotService.PedestalCount(player),
		Prestige = data.Prestige,
		PrestigeCost = Config.PrestigeCost(data.Prestige),
		CompletedSets = PlotService.CompletedSets(data),
		Income = InventoryService.IncomeOf(player),
		Companion = data.Companion,
		Playtime = data.Stats.Playtime,
		Stats = data.Stats,
		Saving = DataService.IsSaving(),
	}
	for k, v in InventoryService.ExtraState(player) do
		state[k] = v
	end
	player:SetAttribute("Tickets", data.Tickets)
	player:SetAttribute("BackpackCount", #data.BackpackItems)
	player:SetAttribute("BackpackCapacity", Config.Backpacks[data.Backpack].Capacity)
	Remotes.Fire("State", player, state)
end

function InventoryService.AddTickets(player: Player, amount: number)
	local data = DataService.Get(player)
	if not data or amount <= 0 then
		return
	end
	data.Tickets += amount
	data.TotalTickets += amount
	player:SetAttribute("Tickets", data.Tickets)
	DataService.MarkDirty(player)
end

------------------------------------------------------------------------------------------
-- Cleaning: moves every fossil from the backpack into the vault and reveals rarities.
------------------------------------------------------------------------------------------
function InventoryService.Clean(player: Player)
	local data = DataService.Get(player)
	if not data or cleaning[player] then
		return
	end
	if #data.BackpackItems == 0 then
		Remotes.Toast(player, "Your backpack is empty. Dig some fossils first!", "info")
		return
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local tableModel = Workspace.MoleyMuseum:FindFirstChild("CleaningTable")
	local point = tableModel and tableModel:FindFirstChild("InteractPoint", true) :: BasePart?
	if not root or not point or (root.Position - point.Position).Magnitude > 22 then
		Remotes.Toast(player, "Walk to the Cleaning Table to clean fossils.", "warn")
		return
	end
	local space = InventoryService.VaultCapacity - #data.Vault
	if space <= 0 then
		Remotes.Toast(player, "Your vault is full! Sell or display fossils first.", "warn")
		return
	end
	cleaning[player] = true
	local revealed = {}
	local count = math.min(space, #data.BackpackItems)
	for _ = 1, count do
		local f = table.remove(data.BackpackItems, 1)
		f.Cleaned = true
		table.insert(data.Vault, f)
		table.insert(revealed, f)
	end
	data.Stats.Cleaned += count
	DataService.MarkDirty(player)
	Remotes.Fire("Reveal", player, revealed)
	InventoryService.SendState(player)
	if #data.BackpackItems > 0 then
		Remotes.Toast(player, "Vault full: " .. #data.BackpackItems .. " fossils stayed in your backpack.", "warn")
	end
	task.delay(math.min(4, count * InventoryService.CleanSecondsPerFossil), function()
		cleaning[player] = nil
	end)
end

------------------------------------------------------------------------------------------
-- Display / undisplay
------------------------------------------------------------------------------------------
function InventoryService.Display(player: Player, fossilId: any, pedestalIndex: any)
	local data = DataService.Get(player)
	if not data or type(fossilId) ~= "string" or #fossilId > 20 then
		return
	end
	if not vaultIndex(data, fossilId) or isDisplayed(data, fossilId) then
		return
	end
	local count = PlotService.PedestalCount(player)
	local index: number? = nil
	if type(pedestalIndex) == "number" and pedestalIndex == math.floor(pedestalIndex) and pedestalIndex >= 1 and pedestalIndex <= count then
		index = pedestalIndex
	else
		for i = 1, count do
			if data.Displayed[tostring(i)] == nil then
				index = i
				break
			end
		end
	end
	if not index then
		Remotes.Toast(player, "Every pedestal is taken. Swap a fossil out first.", "warn")
		return
	end
	local before = #PlotService.CompletedSets(data)
	data.Displayed[tostring(index)] = fossilId
	DataService.MarkDirty(player)
	PlotService.Refresh(player, data)
	local completed = PlotService.CompletedSets(data)
	if #completed > before then
		Remotes.Fire("Effect", player, "SetComplete", { Set = completed[#completed] })
		Remotes.Toast(player, "Skeleton complete! +" .. math.floor(Config.SetIncomeBonus * 100) .. "% income", "great")
	end
	InventoryService.SendState(player)
end

function InventoryService.Undisplay(player: Player, pedestalIndex: any)
	local data = DataService.Get(player)
	if not data or type(pedestalIndex) ~= "number" then
		return
	end
	local k = tostring(math.floor(pedestalIndex))
	if data.Displayed[k] == nil then
		return
	end
	data.Displayed[k] = nil
	DataService.MarkDirty(player)
	PlotService.Refresh(player, data)
	InventoryService.SendState(player)
end

------------------------------------------------------------------------------------------
-- Selling (vault fossils that are not on display)
------------------------------------------------------------------------------------------
function InventoryService.SellPrice(f: any): number
	return Config.FossilIncome(f.Rarity, f.Layer) * Config.SellMultiplier
end

function InventoryService.Sell(player: Player, fossilId: any)
	local data = DataService.Get(player)
	if not data or type(fossilId) ~= "string" or #fossilId > 20 then
		return
	end
	local i = vaultIndex(data, fossilId)
	if not i or isDisplayed(data, fossilId) then
		return
	end
	local f = table.remove(data.Vault, i)
	local price = InventoryService.SellPrice(f)
	InventoryService.AddTickets(player, price)
	Remotes.Fire("Effect", player, "Tickets", { Amount = price })
	InventoryService.SendState(player)
end

------------------------------------------------------------------------------------------
-- Upgrades: always the next tier, paid with Tickets the server holds.
------------------------------------------------------------------------------------------
InventoryService.OnShovelChanged = function(_player: Player) end

function InventoryService.SetShovel(player: Player, tier: number)
	local data = DataService.Get(player)
	if not data then
		return
	end
	data.Shovel = math.clamp(tier, 1, #Config.Shovels)
	DataService.MarkDirty(player)
	InventoryService.OnShovelChanged(player)
	InventoryService.SendState(player)
end

function InventoryService.BuyShovel(player: Player, tier: any)
	local data = DataService.Get(player)
	if not data or type(tier) ~= "number" then
		return
	end
	if tier ~= data.Shovel + 1 or not Config.Shovels[tier] then
		return
	end
	local price = Config.Shovels[tier].Price
	if data.Tickets < price then
		Remotes.Toast(player, "Not enough Tickets yet.", "warn")
		return
	end
	data.Tickets -= price
	InventoryService.SetShovel(player, tier)
	Remotes.Fire("Effect", player, "Upgrade", { Kind = "Shovel", Tier = tier })
	Remotes.Toast(player, "New shovel: " .. Config.Shovels[tier].Name .. "!", "great")
end

function InventoryService.BuyBackpack(player: Player, tier: any)
	local data = DataService.Get(player)
	if not data or type(tier) ~= "number" then
		return
	end
	if tier ~= data.Backpack + 1 or not Config.Backpacks[tier] then
		return
	end
	local price = Config.Backpacks[tier].Price
	if data.Tickets < price then
		Remotes.Toast(player, "Not enough Tickets yet.", "warn")
		return
	end
	data.Tickets -= price
	data.Backpack = tier
	DataService.MarkDirty(player)
	Remotes.Fire("Effect", player, "Upgrade", { Kind = "Backpack", Tier = tier })
	Remotes.Toast(player, "New backpack: " .. Config.Backpacks[tier].Name .. "!", "great")
	InventoryService.SendState(player)
end

function InventoryService.Init()
	Remotes.On("Clean", InventoryService.Clean)
	Remotes.On("Display", InventoryService.Display)
	Remotes.On("Undisplay", InventoryService.Undisplay)
	Remotes.On("Sell", InventoryService.Sell)
	Remotes.On("BuyShovel", InventoryService.BuyShovel)
	Remotes.On("BuyBackpack", InventoryService.BuyBackpack)
	Remotes.On("RequestState", InventoryService.SendState)
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		cleaning[p] = nil
	end)
end

return InventoryService
