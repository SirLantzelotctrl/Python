--!strict
-- Moley Museum: every tunable number lives here. Shared by server and client.
-- The server is the only authority: clients read this for display (prices, odds) only.

local Config = {}

Config.Version = 1

------------------------------------------------------------------------------------------
-- Layers (top to bottom). HP is per block; Value multiplies fossil income from that layer.
------------------------------------------------------------------------------------------
Config.Layers = {
	{ Name = "Dirt", HP = 3, Value = 1, DropChance = 0.32, Color = Color3.fromRGB(124, 84, 54) },
	{ Name = "Clay", HP = 7, Value = 2, DropChance = 0.32, Color = Color3.fromRGB(192, 104, 68) },
	{ Name = "Crystal", HP = 16, Value = 4, DropChance = 0.34, Color = Color3.fromRGB(118, 114, 214) },
	{ Name = "Magma", HP = 36, Value = 9, DropChance = 0.36, Color = Color3.fromRGB(214, 86, 38) },
	{ Name = "Void", HP = 80, Value = 20, DropChance = 0.4, Color = Color3.fromRGB(80, 50, 120) },
}

------------------------------------------------------------------------------------------
-- Rarities. Income is Tickets per second for one displayed fossil (before layer value).
------------------------------------------------------------------------------------------
Config.Rarities = {
	{ Name = "Dusty", Income = 1, Color = Color3.fromRGB(176, 160, 140) },
	{ Name = "Polished", Income = 3, Color = Color3.fromRGB(120, 200, 140) },
	{ Name = "Rare", Income = 10, Color = Color3.fromRGB(80, 160, 255) },
	{ Name = "Ancient", Income = 35, Color = Color3.fromRGB(190, 110, 255) },
	{ Name = "Mythic", Income = 120, Color = Color3.fromRGB(255, 170, 40) },
	{ Name = "Lost", Income = 500, Color = Color3.fromRGB(255, 80, 120) },
}
Config.RarityIndex = {}
for i, r in Config.Rarities do
	Config.RarityIndex[r.Name] = i
end

-- Rarity weights per layer (percent; each row sums to 100). Shown to players in the Odds panel.
Config.RarityOdds = {
	Dirt = { 70, 24, 5, 0.9, 0.1, 0 },
	Clay = { 55, 30, 11, 3, 0.9, 0.1 },
	Crystal = { 40, 33, 18, 6.5, 2, 0.5 },
	Magma = { 28, 32, 24, 11, 4, 1 },
	Void = { 15, 28, 30, 17, 7.5, 2.5 },
}
-- Cave-in fossils: always Rare or better.
Config.CaveInOdds = { 0, 0, 55, 28, 13, 4 }

------------------------------------------------------------------------------------------
-- Skeleton sets: one per layer, 4 pieces each. Displaying all 4 pieces of a set completes it.
------------------------------------------------------------------------------------------
Config.Sets = {
	{ Name = "Trilobite", Layer = "Dirt", Pieces = { "Head Shield", "Thorax", "Tail Shield", "Antenna" } },
	{ Name = "Raptor", Layer = "Clay", Pieces = { "Skull", "Claw", "Ribcage", "Tail" } },
	{ Name = "Pterosaur", Layer = "Crystal", Pieces = { "Crest", "Wing", "Beak", "Spine" } },
	{ Name = "T-Rex", Layer = "Magma", Pieces = { "Skull", "Jaw", "Ribcage", "Femur" } },
	{ Name = "Void Dragon", Layer = "Void", Pieces = { "Horn", "Wing", "Spine", "Heart Stone" } },
}
Config.SetIncomeBonus = 0.5 -- +50% income for each completed set on display

------------------------------------------------------------------------------------------
-- Tools and upgrades
------------------------------------------------------------------------------------------
Config.Shovels = {
	{ Name = "Rusty Shovel", Price = 0, Power = 1, Color = Color3.fromRGB(150, 110, 80) },
	{ Name = "Iron Shovel", Price = 60, Power = 2, Color = Color3.fromRGB(170, 172, 180) },
	{ Name = "Steel Shovel", Price = 350, Power = 4, Color = Color3.fromRGB(120, 150, 170) },
	{ Name = "Gold Shovel", Price = 2000, Power = 8, Color = Color3.fromRGB(232, 190, 104) },
	{ Name = "Crystal Shovel", Price = 12000, Power = 17, Color = Color3.fromRGB(170, 140, 255) },
	{ Name = "Magma Drill", Price = 70000, Power = 36, Color = Color3.fromRGB(255, 110, 50) },
	{ Name = "Void Excavator", Price = 400000, Power = 80, Color = Color3.fromRGB(150, 90, 230) },
}
Config.Backpacks = {
	{ Name = "Pocket Pouch", Price = 0, Capacity = 4 },
	{ Name = "Canvas Sack", Price = 80, Capacity = 7 },
	{ Name = "Explorer Pack", Price = 600, Capacity = 12 },
	{ Name = "Miner's Rucksack", Price = 4000, Capacity = 20 },
	{ Name = "Expedition Pack", Price = 25000, Capacity = 32 },
	{ Name = "Moley's Mega Bag", Price = 150000, Capacity = 50 },
}

------------------------------------------------------------------------------------------
-- Digging
------------------------------------------------------------------------------------------
Config.DigCooldown = 0.28 -- seconds between hits (server-enforced)
Config.DigRange = 16 -- studs from the character to the block
Config.BlockRespawnSeconds = 150
Config.SellMultiplier = 25 -- selling a cleaned fossil pays income-per-second x this

------------------------------------------------------------------------------------------
-- Museum and income
------------------------------------------------------------------------------------------
Config.PedestalCount = 8
Config.VipPedestalCount = 4
Config.IncomeTickSeconds = 1
Config.MaxVisitorsPerPlot = 8

------------------------------------------------------------------------------------------
-- First five minutes (generous onboarding; all server-side)
------------------------------------------------------------------------------------------
Config.Onboarding = {
	GuaranteedRareBySeconds = 60, -- the first fossil found is forced to be Rare
	FreeShovelAtSeconds = 90, -- free Iron Shovel if they haven't bought one
	FirstSetFossils = 4, -- the first 4 fossils from Dirt are the 4 Trilobite pieces
	FirstFossilDropChance = 0.75, -- drop chance until the starter set is found
	NoPromptsBeforeSeconds = 300, -- no purchase prompts in the first 5 minutes
}

------------------------------------------------------------------------------------------
-- Cave-in event
------------------------------------------------------------------------------------------
Config.CaveIn = {
	IntervalSeconds = 600,
	WarningSeconds = 10,
	ExposedSeconds = 60,
	SpecialBlocks = 6,
}

------------------------------------------------------------------------------------------
-- Grand Reopening (prestige)
------------------------------------------------------------------------------------------
Config.Prestige = {
	BaseCost = 250000, -- Tickets needed for the first Grand Reopening
	CostGrowth = 3, -- each next one costs 3x more
	MultiplierPerLevel = 0.5, -- +50% permanent income per level
}
Config.Themes = {
	{ Name = "Classic", Wall = Color3.fromRGB(236, 196, 148), Floor = Color3.fromRGB(242, 234, 218), Trim = Color3.fromRGB(176, 110, 78), FloorMaterial = Enum.Material.Marble },
	{ Name = "Crystal Hall", Wall = Color3.fromRGB(150, 170, 230), Floor = Color3.fromRGB(210, 225, 255), Trim = Color3.fromRGB(110, 90, 200), FloorMaterial = Enum.Material.Glass },
	{ Name = "Lava Forge", Wall = Color3.fromRGB(80, 56, 52), Floor = Color3.fromRGB(60, 44, 40), Trim = Color3.fromRGB(255, 120, 50), FloorMaterial = Enum.Material.Basalt },
	{ Name = "Starry Void", Wall = Color3.fromRGB(46, 34, 80), Floor = Color3.fromRGB(28, 22, 52), Trim = Color3.fromRGB(190, 140, 255), FloorMaterial = Enum.Material.Slate },
	{ Name = "Golden Palace", Wall = Color3.fromRGB(250, 226, 160), Floor = Color3.fromRGB(255, 244, 210), Trim = Color3.fromRGB(232, 180, 60), FloorMaterial = Enum.Material.Marble },
}

------------------------------------------------------------------------------------------
-- Rate limits for every RemoteEvent: tokens refill per second, burst = bucket size.
------------------------------------------------------------------------------------------
Config.RateLimits = {
	Dig = { Rate = 6, Burst = 8 },
	Display = { Rate = 3, Burst = 6 },
	Undisplay = { Rate = 3, Burst = 6 },
	Sell = { Rate = 4, Burst = 8 },
	BuyShovel = { Rate = 2, Burst = 3 },
	BuyBackpack = { Rate = 2, Burst = 3 },
	Clean = { Rate = 1, Burst = 2 },
	Surface = { Rate = 0.5, Burst = 1 },
	RequestState = { Rate = 1, Burst = 3 },
	Prestige = { Rate = 0.2, Burst = 1 },
	EquipCompanion = { Rate = 1, Burst = 2 },
	BuyProduct = { Rate = 1, Burst = 2 },
}

------------------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------------------
function Config.FossilIncome(rarityName: string, layerName: string): number
	local r = Config.Rarities[Config.RarityIndex[rarityName]]
	local layerValue = 1
	for _, l in Config.Layers do
		if l.Name == layerName then
			layerValue = l.Value
		end
	end
	return r.Income * layerValue
end

function Config.LayerByName(name: string)
	for i, l in Config.Layers do
		if l.Name == name then
			return l, i
		end
	end
	return nil, nil
end

function Config.SetByLayer(layerName: string)
	for _, s in Config.Sets do
		if s.Layer == layerName then
			return s
		end
	end
	return nil
end

function Config.SetByName(name: string)
	for _, s in Config.Sets do
		if s.Name == name then
			return s
		end
	end
	return nil
end

function Config.PrestigeCost(level: number): number
	return math.floor(Config.Prestige.BaseCost * Config.Prestige.CostGrowth ^ level)
end

function Config.ThemeForLevel(level: number)
	return Config.Themes[(level % #Config.Themes) + 1]
end

return Config
