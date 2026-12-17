-- Ticket income every second from displayed fossils, set bonuses, prestige and the 2x pass.
-- Also runs playtime and the free shovel gift of the first minutes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))

local DataService = require(script.Parent.DataService)
local Remotes = require(script.Parent.Remotes)
local PlotService = require(script.Parent.PlotService)
local InventoryService = require(script.Parent.InventoryService)

local IncomeService = {}

-- Set by MonetizationService.
IncomeService.PassMultiplier = function(_player: Player): number
	return 1
end

function IncomeService.Breakdown(player: Player): (number, number, number, number)
	local data = DataService.Get(player)
	if not data then
		return 0, 1, 1, 1
	end
	local base = 0
	for _, id in data.Displayed do
		local f = PlotService.FindFossil(data, id)
		if f then
			base += Config.FossilIncome(f.Rarity, f.Layer)
		end
	end
	local sets = 1 + #PlotService.CompletedSets(data) * Config.SetIncomeBonus
	local prestige = 1 + data.Prestige * Config.Prestige.MultiplierPerLevel
	local pass = IncomeService.PassMultiplier(player)
	return base, sets, prestige, pass
end

function IncomeService.IncomeOf(player: Player): number
	local base, sets, prestige, pass = IncomeService.Breakdown(player)
	return math.floor(base * sets * prestige * pass + 0.5)
end

local function visitorsFor(data: any): number
	local n = 0
	for _ in data.Displayed do
		n += 1
	end
	return math.min(Config.MaxVisitorsPerPlot, n)
end

local function tick(player: Player, data: any)
	data.Stats.Playtime += 1
	player:SetAttribute("Playtime", data.Stats.Playtime)
	local income = IncomeService.IncomeOf(player)
	player:SetAttribute("Income", income)
	if income > 0 then
		data.Tickets += income
		data.TotalTickets += income
		player:SetAttribute("Tickets", data.Tickets)
		DataService.MarkDirty(player)
	end
	local plot = PlotService.GetPlot(player)
	if plot then
		plot:SetAttribute("Visitors", visitorsFor(data))
		plot:SetAttribute("Income", income)
	end
	-- Onboarding: free Iron Shovel by minute 2 for anyone still on the starter shovel.
	if not data.Onboarding.ShovelGift and data.Stats.Playtime >= Config.Onboarding.FreeShovelAtSeconds then
		data.Onboarding.ShovelGift = true
		if data.Shovel < 2 then
			InventoryService.SetShovel(player, 2)
			Remotes.Fire("Effect", player, "Upgrade", { Kind = "Shovel", Tier = 2, Gift = true })
			Remotes.Toast(player, "Moley's gift: a free Iron Shovel! Digs twice as fast.", "great")
		end
	end
end

function IncomeService.Init()
	InventoryService.IncomeOf = IncomeService.IncomeOf
	task.spawn(function()
		while true do
			task.wait(Config.IncomeTickSeconds)
			for _, player in Players:GetPlayers() do
				local data = DataService.Get(player)
				if data then
					local ok, err = pcall(tick, player, data)
					if not ok then
						warn("[MoleyMuseum] income tick: " .. tostring(err))
					end
				end
			end
		end
	end)
end

return IncomeService
