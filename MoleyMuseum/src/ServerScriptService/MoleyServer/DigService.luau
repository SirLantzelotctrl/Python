--!strict
-- The shared dig pit: block health, exposure checks, fossil drops, respawning and the shovel tool.
-- Every hit is validated here (block exists, is exposed, is in range, cooldown respected).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local DataService = require(script.Parent.DataService)
local Remotes = require(script.Parent.Remotes)

local DigService = {}

type Cell = {
	Part: BasePart,
	Folder: Instance,
	Alive: boolean,
	HP: number,
	MaxHP: number,
	Layer: string,
	GX: number,
	GZ: number,
	Row: number,
	RespawnAt: number,
	Special: boolean,
	Original: { Color: Color3, Material: Enum.Material },
}

local cells: { [string]: Cell } = {}
local byPart: { [BasePart]: Cell } = {}
local grid = 10
local rows = 10
local pit: Folder
local surfacePoint: BasePart
local pitCenter: Vector3
local pitHalf = 25
local lastHit: { [Player]: number } = {}
local rng = Random.new()

-- Hooks other services set (boost multipliers, cave-in rules).
DigService.DropChanceMultiplier = function(_player: Player): number
	return 1
end

local function key(gx: number, gz: number, row: number): string
	return gx .. "_" .. gz .. "_" .. row
end

local function isSolid(gx: number, gz: number, row: number): boolean
	if gx < 1 or gx > grid or gz < 1 or gz > grid or row > rows then
		return true -- walls and bedrock
	end
	if row < 1 then
		return false -- open air above the pit
	end
	local c = cells[key(gx, gz, row)]
	return c ~= nil and c.Alive
end

function DigService.IsExposed(c: Cell): boolean
	return not isSolid(c.GX, c.GZ, c.Row - 1)
		or not isSolid(c.GX + 1, c.GZ, c.Row)
		or not isSolid(c.GX - 1, c.GZ, c.Row)
		or not isSolid(c.GX, c.GZ + 1, c.Row)
		or not isSolid(c.GX, c.GZ - 1, c.Row)
		or not isSolid(c.GX, c.GZ, c.Row + 1)
end

function DigService.Init()
	pit = Workspace:WaitForChild("MoleyMuseum"):WaitForChild("DigPit") :: Folder
	grid = pit:GetAttribute("Grid") :: number
	rows = pit:GetAttribute("Rows") :: number
	local bs = pit:GetAttribute("BlockSize") :: number
	pitHalf = grid * bs / 2
	local origin = pit:GetAttribute("Origin") :: Vector3
	pitCenter = origin + Vector3.new(pitHalf, 0, pitHalf)
	surfacePoint = pit:WaitForChild("SurfacePoint") :: BasePart
	for _, layerFolder in (pit:WaitForChild("Blocks") :: Folder):GetChildren() do
		for _, part in layerFolder:GetChildren() do
			if part:IsA("BasePart") then
				local layerName = part:GetAttribute("Layer") :: string
				local layer = Config.LayerByName(layerName)
				local c: Cell = {
					Part = part,
					Folder = layerFolder,
					Alive = true,
					HP = layer.HP,
					MaxHP = layer.HP,
					Layer = layerName,
					GX = part:GetAttribute("GridX") :: number,
					GZ = part:GetAttribute("GridZ") :: number,
					Row = part:GetAttribute("Row") :: number,
					RespawnAt = 0,
					Special = false,
					Original = { Color = part.Color, Material = part.Material },
				}
				cells[key(c.GX, c.GZ, c.Row)] = c
				byPart[part] = c
			end
		end
	end
	Players.PlayerRemoving:Connect(function(p)
		lastHit[p] = nil
	end)
	task.spawn(DigService._respawnLoop)
end

function DigService.CellCount(): (number, number)
	local alive, total = 0, 0
	for _, c in cells do
		total += 1
		if c.Alive then
			alive += 1
		end
	end
	return alive, total
end

function DigService.GetCellByPart(part: BasePart): Cell?
	return byPart[part]
end

function DigService.ExposedCells(): { Cell }
	local list = {}
	for _, c in cells do
		if c.Alive and DigService.IsExposed(c) then
			table.insert(list, c)
		end
	end
	return list
end

function DigService.InPit(position: Vector3): boolean
	local d = position - pitCenter
	return math.abs(d.X) <= pitHalf + 1 and math.abs(d.Z) <= pitHalf + 1 and position.Y < 2
end

------------------------------------------------------------------------------------------
-- Fossil rolls
------------------------------------------------------------------------------------------
local function rollPiece(data: any, set: any): string
	-- Starter set: the first 4 Dirt fossils are the 4 Trilobite pieces, so the first set completes fast.
	if set.Name == Config.Sets[1].Name and data.Onboarding.StarterPieces < Config.Onboarding.FirstSetFossils then
		local owned = {}
		for _, f in data.Vault do
			if f.Set == set.Name then
				owned[f.Piece] = true
			end
		end
		for _, f in data.BackpackItems do
			if f.Set == set.Name then
				owned[f.Piece] = true
			end
		end
		for _, piece in set.Pieces do
			if not owned[piece] then
				return piece
			end
		end
	end
	return set.Pieces[rng:NextInteger(1, #set.Pieces)]
end

local function rollRarity(data: any, layerName: string, special: boolean): string
	if not data.Onboarding.RareGiven then
		data.Onboarding.RareGiven = true
		return "Rare" -- guaranteed Rare: the very first fossil
	end
	local weights = if special then Config.CaveInOdds else Config.RarityOdds[layerName]
	return Config.Rarities[Util.WeightedPick(weights, rng)].Name
end

function DigService.RollFossil(player: Player, layerName: string, special: boolean): any?
	local data = DataService.Get(player)
	local set = Config.SetByLayer(layerName)
	if not data or not set then
		return nil
	end
	local fossil = {
		Id = DataService.NewId(data),
		Layer = layerName,
		Set = set.Name,
		Piece = rollPiece(data, set),
		Rarity = rollRarity(data, layerName, special),
		Found = os.time(),
	}
	if set.Name == Config.Sets[1].Name then
		data.Onboarding.StarterPieces += 1
	end
	return fossil
end

local function dropChance(player: Player, data: any, layer: any, special: boolean): number
	if special then
		return 1
	end
	local chance = layer.DropChance
	if data.Onboarding.StarterPieces < Config.Onboarding.FirstSetFossils then
		chance = math.max(chance, Config.Onboarding.FirstFossilDropChance)
	end
	if data.Stats.Fossils == 0 then
		chance = 1 -- the first block always holds a fossil
	end
	return math.min(1, chance * DigService.DropChanceMultiplier(player))
end

------------------------------------------------------------------------------------------
-- Digging
------------------------------------------------------------------------------------------
local function breakCell(c: Cell)
	c.Alive = false
	c.HP = 0
	c.RespawnAt = os.clock() + Config.BlockRespawnSeconds
	if c.Special then
		DigService.ClearSpecial(c)
	end
	c.Part.Parent = nil
end

local function restoreCell(c: Cell)
	local layer = Config.LayerByName(c.Layer)
	c.Alive = true
	c.HP = layer.HP
	c.Part.Parent = c.Folder
end

-- Returns (ok, result) where result is "hit" | "broke" | an error reason. Used by the remote and tests.
function DigService.Hit(player: Player, block: any): (boolean, string)
	if typeof(block) ~= "Instance" or not block:IsA("BasePart") then
		return false, "bad block"
	end
	local c = byPart[block :: BasePart]
	if not c or not c.Alive then
		return false, "no block"
	end
	local data = DataService.Get(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not data or not root then
		return false, "no character"
	end
	local now = os.clock()
	if now - (lastHit[player] or 0) < Config.DigCooldown * 0.85 then
		return false, "cooldown"
	end
	if (root.Position - c.Part.Position).Magnitude > Config.DigRange then
		return false, "too far"
	end
	if not DigService.IsExposed(c) then
		return false, "buried"
	end
	lastHit[player] = now
	local shovel = Config.Shovels[data.Shovel] or Config.Shovels[1]
	c.HP -= shovel.Power
	if c.HP > 0 then
		return true, "hit"
	end

	local layer = Config.LayerByName(c.Layer)
	local special = c.Special
	breakCell(c)
	data.Stats.Blocks += 1
	DataService.MarkDirty(player)

	if rng:NextNumber() < dropChance(player, data, layer, special) then
		local capacity = Config.Backpacks[data.Backpack].Capacity
		if #data.BackpackItems >= capacity then
			Remotes.Toast(player, "Backpack full! Clean your fossils at the Cleaning Table.", "warn")
			Remotes.Fire("Effect", player, "BackpackFull")
		else
			local fossil = DigService.RollFossil(player, c.Layer, special)
			if fossil then
				table.insert(data.BackpackItems, fossil)
				data.Stats.Fossils += 1
				player:SetAttribute("BackpackCount", #data.BackpackItems)
				-- The client learns layer and set only; rarity stays secret until cleaning.
				Remotes.Fire("Effect", player, "FossilFound", { Layer = fossil.Layer, Set = fossil.Set, Special = special, Position = block.Position })
				DigService.OnFossil(player, fossil)
			end
		end
	end
	return true, "broke"
end

DigService.OnFossil = function(_player: Player, _fossil: any) end

function DigService.SendToSurface(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local offset = Vector3.new(rng:NextNumber(-4, 4), 0, rng:NextNumber(-2, 2))
		character:PivotTo(CFrame.new(surfacePoint.Position + offset) * CFrame.Angles(0, math.pi, 0))
	end
end

------------------------------------------------------------------------------------------
-- Respawning, refills and special (cave-in) blocks
------------------------------------------------------------------------------------------
local function cellOccupied(c: Cell): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local chars = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(chars, p.Character)
		end
	end
	if #chars == 0 then
		return false
	end
	params.FilterDescendantsInstances = chars
	local hits = Workspace:GetPartBoundsInBox(c.Part.CFrame, c.Part.Size * 1.05, params)
	return #hits > 0
end

function DigService._respawnLoop()
	while true do
		task.wait(2)
		local now = os.clock()
		for _, c in cells do
			if not c.Alive and now >= c.RespawnAt then
				if cellOccupied(c) then
					c.RespawnAt = now + 10
				else
					restoreCell(c)
				end
			end
		end
	end
end

-- Refill the whole pit (cave-in). Players inside are lifted to the surface first.
function DigService.RefillAll()
	for _, p in Players:GetPlayers() do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and DigService.InPit(root.Position) and root.Position.Y < -1 then
			DigService.SendToSurface(p)
		end
	end
	task.wait(0.2)
	for _, c in cells do
		if not c.Alive then
			restoreCell(c)
		end
	end
end

function DigService.MakeSpecial(c: Cell)
	c.Special = true
	c.Part.Material = Enum.Material.Neon
	c.Part.Color = Color3.fromRGB(255, 214, 120)
	c.Part:SetAttribute("Special", true)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "SpecialSparkle"
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 230, 150))
	sparkle.LightEmission = 1
	sparkle.Rate = 8
	sparkle.Lifetime = NumberRange.new(0.8, 1.2)
	sparkle.Size = NumberSequence.new(0.6, 0)
	sparkle.Speed = NumberRange.new(1, 3)
	sparkle.SpreadAngle = Vector2.new(60, 60)
	sparkle.EmissionDirection = Enum.NormalId.Top
	sparkle.Parent = c.Part
end

function DigService.ClearSpecial(c: Cell)
	c.Special = false
	c.Part.Material = c.Original.Material
	c.Part.Color = c.Original.Color
	c.Part:SetAttribute("Special", nil)
	local s = c.Part:FindFirstChild("SpecialSparkle")
	if s then
		s:Destroy()
	end
end

function DigService.SpecialCells(): { Cell }
	local list = {}
	for _, c in cells do
		if c.Special then
			table.insert(list, c)
		end
	end
	return list
end

function DigService.TopRowCells(): { Cell }
	local list = {}
	for _, c in cells do
		if c.Row == 1 and c.Alive then
			table.insert(list, c)
		end
	end
	return list
end

------------------------------------------------------------------------------------------
-- Shovel tool
------------------------------------------------------------------------------------------
function DigService.GiveShovel(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local tier = Config.Shovels[data.Shovel] or Config.Shovels[1]
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	for _, container in { backpack, character } do
		if container then
			for _, t in container:GetChildren() do
				if t:IsA("Tool") and t:GetAttribute("MoleyShovel") then
					t:Destroy()
				end
			end
		end
	end
	local tool = Instance.new("Tool")
	tool.Name = tier.Name
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.ToolTip = "Dig! Power " .. tier.Power
	tool:SetAttribute("MoleyShovel", true)
	tool:SetAttribute("Power", tier.Power)
	-- Shaft runs along the handle's Z axis; the hand holds it near the top.
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 0.3, 4.2)
	handle.Color = Color3.fromRGB(150, 98, 62)
	handle.Material = Enum.Material.Wood
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool
	local blade = Instance.new("Part")
	blade.Name = "Blade"
	blade.Size = Vector3.new(1.3, 0.2, 1.6)
	blade.Color = tier.Color
	blade.Material = if data.Shovel >= 5 then Enum.Material.Neon else Enum.Material.Metal
	blade.CanCollide = false
	blade.Massless = true
	blade.CFrame = handle.CFrame * CFrame.new(0, 0, -2.7)
	blade.Parent = tool
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = blade
	weld.Parent = handle
	tool.Grip = CFrame.new(0, 0, 1.5) * CFrame.Angles(math.rad(-20), 0, 0)
	tool.Parent = backpack or player
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and backpack then
		humanoid:EquipTool(tool)
	end
end

local _ = Util
return DigService
