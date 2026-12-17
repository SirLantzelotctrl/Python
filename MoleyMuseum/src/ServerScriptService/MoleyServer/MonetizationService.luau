-- Game passes and developer products. ProcessReceipt grants each PurchaseId exactly once:
-- the id is written into the player's save and the save is committed before Roblox is told
-- PurchaseGranted. A receipt seen again (retry after a crash or a lost reply) is acknowledged
-- without granting twice.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local Monetization = require(Shared:WaitForChild("Monetization"))

local DataService = require(script.Parent.DataService)
local Remotes = require(script.Parent.Remotes)
local InventoryService = require(script.Parent.InventoryService)
local IncomeService = require(script.Parent.IncomeService)
local PlotService = require(script.Parent.PlotService)
local CaveInService = require(script.Parent.CaveInService)
local DigService = require(script.Parent.DigService)

local MonetizationService = {}

local MAX_RECEIPTS = 100
local owned: { [Player]: { [string]: boolean } } = {}
local productById: { [number]: string } = {}
local passById: { [number]: string } = {}

for key, p in Monetization.Products do
	if p.Id ~= 0 then
		productById[p.Id] = key
	end
end
for key, p in Monetization.GamePasses do
	if p.Id ~= 0 then
		passById[p.Id] = key
	end
end

function MonetizationService.Owns(player: Player, passKey: string): boolean
	local o = owned[player]
	return o ~= nil and o[passKey] == true
end

local function applyPass(player: Player, key: string)
	owned[player] = owned[player] or {}
	owned[player][key] = true
	player:SetAttribute("Pass_" .. key, true)
	if key == "VipWing" then
		PlotService.EnsureVipWing(player)
		local data = DataService.Get(player)
		if data then
			PlotService.Refresh(player, data)
		end
	end
	InventoryService.SendState(player)
end

function MonetizationService.LoadPasses(player: Player)
	owned[player] = {}
	for key, pass in Monetization.GamePasses do
		local has = false
		if RunService:IsStudio() and Monetization.StudioOwnsAllPasses then
			has = true
		elseif pass.Id ~= 0 then
			local ok, result = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.Id)
			has = ok and result == true
		end
		if has then
			applyPass(player, key)
		end
	end
end

------------------------------------------------------------------------------------------
-- Granting products
------------------------------------------------------------------------------------------
local function grantProduct(player: Player, data: any, key: string): boolean
	local p = Monetization.Products[key]
	if not p then
		return false
	end
	if p.Kind == "Tickets" then
		local income = IncomeService.IncomeOf(player)
		local amount = math.max(Monetization.TicketPackFloor[key] or 0, income * 60 * p.Minutes)
		data.Tickets += amount
		data.TotalTickets += amount
		player:SetAttribute("Tickets", data.Tickets)
		Remotes.Fire("Effect", player, "Tickets", { Amount = amount })
		Remotes.Toast(player, "+" .. amount .. " Tickets! Thank you!", "great")
	elseif p.Kind == "Finder" then
		local now = os.time()
		data.Boosts.FossilFinderUntil = math.max(data.Boosts.FossilFinderUntil, now) + p.Minutes * 60
		player:SetAttribute("FinderUntil", data.Boosts.FossilFinderUntil)
		Remotes.Toast(player, "Fossil Finder on: double fossil drops for " .. p.Minutes .. " minutes!", "great")
	elseif p.Kind == "CaveIn" then
		if not CaveInService.TriggerNow() then
			-- One is already running: still a fair grant, give a Finder bonus instead of nothing.
			data.Boosts.FossilFinderUntil = math.max(data.Boosts.FossilFinderUntil, os.time()) + 5 * 60
			player:SetAttribute("FinderUntil", data.Boosts.FossilFinderUntil)
			Remotes.Toast(player, "A cave-in is already happening! You got 5 min of Fossil Finder too.", "great")
		else
			Remotes.Toast(player, player.DisplayName .. " triggered a cave-in!", "great")
		end
	end
	return true
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = DataService.Get(player)
	if not data or data._Temporary then
		-- Without a real save we can't prove the grant happened once: let Roblox retry later.
		if not (data and RunService:IsStudio()) then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
	end
	local purchaseId = tostring(info.PurchaseId)
	for _, r in data.Receipts do
		if r == purchaseId then
			return Enum.ProductPurchaseDecision.PurchaseGranted -- already granted earlier
		end
	end
	local key = productById[info.ProductId]
	if not key then
		warn("[MoleyMuseum] unknown product id " .. tostring(info.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- Snapshot so a failed save can undo the grant and be retried cleanly.
	local before = { Tickets = data.Tickets, TotalTickets = data.TotalTickets, Finder = data.Boosts.FossilFinderUntil }
	if not grantProduct(player, data, key) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	table.insert(data.Receipts, purchaseId)
	while #data.Receipts > MAX_RECEIPTS do
		table.remove(data.Receipts, 1)
	end
	DataService.MarkDirty(player)
	local saved = DataService.Save(player, false)
	if saved == false and DataService.IsSaving() then
		table.remove(data.Receipts, table.find(data.Receipts, purchaseId) :: number)
		data.Tickets, data.TotalTickets, data.Boosts.FossilFinderUntil = before.Tickets, before.TotalTickets, before.Finder
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	InventoryService.SendState(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

------------------------------------------------------------------------------------------
-- Prompting (server-side so the 5-minute "no prompts" rule can't be bypassed by the UI)
------------------------------------------------------------------------------------------
function MonetizationService.CanPrompt(player: Player): boolean
	local data = DataService.Get(player)
	return data ~= nil and data.Stats.Playtime >= Config.Onboarding.NoPromptsBeforeSeconds
end

function MonetizationService.Prompt(player: Player, kind: any, key: any)
	if type(kind) ~= "string" or type(key) ~= "string" then
		return
	end
	if not MonetizationService.CanPrompt(player) then
		Remotes.Toast(player, "The Robux shop opens after your first 5 minutes. Keep digging!", "info")
		return
	end
	if kind == "Pass" then
		local pass = Monetization.GamePasses[key]
		if not pass then
			return
		end
		if MonetizationService.Owns(player, key) then
			Remotes.Toast(player, "You already own " .. pass.Name .. ".", "info")
		elseif pass.Id == 0 then
			Remotes.Toast(player, pass.Name .. " isn't on sale yet (no Creator Hub ID).", "warn")
		else
			MarketplaceService:PromptGamePassPurchase(player, pass.Id)
		end
	elseif kind == "Product" then
		local product = Monetization.Products[key]
		if not product then
			return
		end
		if product.Id == 0 then
			Remotes.Toast(player, product.Name .. " isn't on sale yet (no Creator Hub ID).", "warn")
		else
			MarketplaceService:PromptProductPurchase(player, product.Id)
		end
	end
end

function MonetizationService.Init()
	IncomeService.PassMultiplier = function(player)
		return if MonetizationService.Owns(player, "TwoXTickets") then 2 else 1
	end
	DigService.DropChanceMultiplier = function(player)
		local data = DataService.Get(player)
		if data and data.Boosts.FossilFinderUntil > os.time() then
			return Monetization.FossilFinderDropMultiplier
		end
		return 1
	end
	InventoryService.ExtraState = function(player)
		local data = DataService.Get(player)
		local passes = {}
		for key in Monetization.GamePasses do
			passes[key] = MonetizationService.Owns(player, key)
		end
		return {
			Passes = passes,
			FinderUntil = data and data.Boosts.FossilFinderUntil or 0,
			CanPrompt = MonetizationService.CanPrompt(player),
			CaveInRunning = CaveInService.IsRunning(),
		}
	end
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		local key = passById[passId]
		if purchased and key then
			applyPass(player, key)
			Remotes.Toast(player, "Thanks! " .. Monetization.GamePasses[key].Name .. " unlocked.", "great")
		end
	end)
	Remotes.On("BuyProduct", MonetizationService.Prompt)
	Players.PlayerRemoving:Connect(function(p)
		owned[p] = nil
	end)
end

local _ = Workspace
return MonetizationService
