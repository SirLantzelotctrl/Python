-- Moley Museum server entry point. Wires every service together and handles join/leave.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

if not Workspace:FindFirstChild("MoleyMuseum") then
	warn("[MoleyMuseum] Workspace.MoleyMuseum is missing. Run studio/01_BuildWorld.lua first.")
	return
end

local Remotes = require(script.Remotes)
local DataService = require(script.DataService)
local PlotService = require(script.PlotService)
local DigService = require(script.DigService)
local InventoryService = require(script.InventoryService)
local IncomeService = require(script.IncomeService)
local CaveInService = require(script.CaveInService)
local ProgressionService = require(script.ProgressionService)
local MonetizationService = require(script.MonetizationService)

Remotes.Init()
DataService.Init()
PlotService.Init()
DigService.Init()
InventoryService.Init()
IncomeService.Init()
CaveInService.Init()
ProgressionService.Init()
MonetizationService.Init()

Remotes.On("Dig", function(player, block)
	local ok, result = DigService.Hit(player, block)
	if ok then
		local cell = DigService.GetCellByPart(block)
		Remotes.Fire("Effect", player, "Hit", { Block = block, Broke = result == "broke", HP = cell and cell.HP or 0, MaxHP = cell and cell.MaxHP or 1 })
		if result == "broke" then
			InventoryService.SendState(player)
		end
	end
end)

InventoryService.OnShovelChanged = function(player)
	DigService.GiveShovel(player)
end

local function onCharacter(player: Player, character: Model)
	local data = DataService.Get(player)
	if not data then
		return
	end
	character:WaitForChild("HumanoidRootPart", 10)
	task.wait(0.2)
	DigService.GiveShovel(player)
end

local function onJoin(player: Player)
	local data = DataService.Load(player)
	if not data then
		return
	end
	local plot = PlotService.Assign(player)
	if plot then
		PlotService.ApplyTheme(plot, data.Prestige)
		PlotService.Refresh(player, data)
	else
		warn("[MoleyMuseum] no free museum plot for " .. player.Name)
	end
	player:SetAttribute("Prestige", data.Prestige)
	player:SetAttribute("Companion", data.Companion)
	player:SetAttribute("FinderUntil", data.Boosts.FossilFinderUntil)
	player:SetAttribute("Playtime", data.Stats.Playtime)
	MonetizationService.LoadPasses(player)
	player.CharacterAdded:Connect(function(c)
		onCharacter(player, c)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end
	InventoryService.SendState(player)
	player:SetAttribute("Loaded", true)
end

local function onLeave(player: Player)
	PlotService.Release(player)
	DataService.Release(player)
end

Players.PlayerAdded:Connect(onJoin)
Players.PlayerRemoving:Connect(onLeave)
for _, p in Players:GetPlayers() do
	task.spawn(onJoin, p)
end
DataService.StartAutosave()

require(script.TestHook).Init({
	DigService = DigService, InventoryService = InventoryService, DataService = DataService,
	IncomeService = IncomeService, CaveInService = CaveInService, PlotService = PlotService,
})

print("[MoleyMuseum] server ready")
