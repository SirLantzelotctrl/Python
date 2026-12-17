--!strict
-- Museum plots: assignment, owner sign, displayed fossil models, set glow, themes and VIP wing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local FossilModels = require(Shared:WaitForChild("FossilModels"))

local PlotService = {}

local plotsFolder: Folder
local owners: { [Player]: Model } = {}

local function pedestalsOf(plot: Model): { Model }
	local list = {}
	for _, ped in (plot:WaitForChild("Pedestals") :: Folder):GetChildren() do
		if ped:IsA("Model") then
			list[ped:GetAttribute("PedestalIndex") :: number] = ped
		end
	end
	return list
end

function PlotService.Init()
	plotsFolder = Workspace:WaitForChild("MoleyMuseum"):WaitForChild("MuseumPlots") :: Folder
	for _, plot in plotsFolder:GetChildren() do
		plot:SetAttribute("OwnerUserId", 0)
		plot:SetAttribute("Visitors", 0)
	end
end

function PlotService.GetPlot(player: Player): Model?
	return owners[player]
end

function PlotService.PedestalCount(player: Player): number
	local plot = owners[player]
	if not plot then
		return Config.PedestalCount
	end
	local n = 0
	for _ in pedestalsOf(plot) do
		n += 1
	end
	return n
end

function PlotService.Assign(player: Player): Model?
	local free: Model? = nil
	local ordered = plotsFolder:GetChildren()
	table.sort(ordered, function(a, b)
		return (a:GetAttribute("PlotId") or 0) < (b:GetAttribute("PlotId") or 0)
	end)
	for _, plot in ordered do
		if plot:IsA("Model") and plot:GetAttribute("OwnerUserId") == 0 then
			free = plot
			break
		end
	end
	if not free then
		return nil
	end
	local plot = free :: Model
	owners[player] = plot
	plot:SetAttribute("OwnerUserId", player.UserId)
	plot:SetAttribute("OwnerName", player.DisplayName)
	player:SetAttribute("PlotId", plot:GetAttribute("PlotId"))
	local label = plot:FindFirstChild("OwnerLabel", true)
	if label and label:IsA("TextLabel") then
		label.Text = player.DisplayName .. "'s Museum"
	end
	return plot
end

local function clearDisplay(ped: Model)
	local existing = ped:FindFirstChild("Display")
	if existing then
		existing:Destroy()
	end
	ped:SetAttribute("Occupied", false)
	ped:SetAttribute("FossilId", nil)
	local cap = ped:FindFirstChild("Cap") :: BasePart?
	if cap then
		cap.Material = Enum.Material.SmoothPlastic
		cap.Color = Color3.fromRGB(232, 190, 104)
		local glow = cap:FindFirstChild("SetGlow")
		if glow then
			glow:Destroy()
		end
	end
end

function PlotService.Release(player: Player)
	local plot = owners[player]
	owners[player] = nil
	if not plot then
		return
	end
	for _, ped in pedestalsOf(plot) do
		clearDisplay(ped)
	end
	local vip = plot:FindFirstChild("VipWing")
	if vip then
		vip:Destroy()
		for _, ped in (plot:WaitForChild("Pedestals") :: Folder):GetChildren() do
			if (ped:GetAttribute("PedestalIndex") :: number) > Config.PedestalCount then
				ped:Destroy()
			end
		end
	end
	plot:SetAttribute("OwnerUserId", 0)
	plot:SetAttribute("OwnerName", nil)
	plot:SetAttribute("Visitors", 0)
	plot:SetAttribute("Income", 0)
	plot:SetAttribute("CompletedSets", 0)
	local label = plot:FindFirstChild("OwnerLabel", true)
	if label and label:IsA("TextLabel") then
		label.Text = "MUSEUM PLOT " .. tostring(plot:GetAttribute("PlotId"))
	end
	PlotService.ApplyTheme(plot, 0)
end

function PlotService.FindFossil(data: any, id: string): any
	for _, f in data.Vault do
		if f.Id == id then
			return f
		end
	end
	return nil
end

-- Which sets are complete on display (all 4 pieces, any rarity).
function PlotService.CompletedSets(data: any): { string }
	local have: { [string]: { [string]: boolean } } = {}
	for _, id in data.Displayed do
		local f = PlotService.FindFossil(data, id)
		if f then
			have[f.Set] = have[f.Set] or {}
			have[f.Set][f.Piece] = true
		end
	end
	local done = {}
	for _, set in Config.Sets do
		local pieces = have[set.Name]
		if pieces then
			local all = true
			for _, piece in set.Pieces do
				if not pieces[piece] then
					all = false
				end
			end
			if all then
				table.insert(done, set.Name)
			end
		end
	end
	return done
end

-- Rebuild every pedestal's fossil model from the save data.
function PlotService.Refresh(player: Player, data: any)
	local plot = owners[player]
	if not plot then
		return
	end
	local completed = PlotService.CompletedSets(data)
	for index, ped in pedestalsOf(plot) do
		local id = data.Displayed[tostring(index)]
		local fossil = id and PlotService.FindFossil(data, id)
		if not fossil then
			data.Displayed[tostring(index)] = nil
			clearDisplay(ped)
		elseif ped:GetAttribute("FossilId") ~= id then
			clearDisplay(ped)
			local cap = ped:FindFirstChild("Cap") :: BasePart
			local point = cap:FindFirstChild("DisplayPoint") :: Attachment
			local model = FossilModels.Build(fossil.Set, fossil.Piece, fossil.Rarity, 1)
			model.Name = "Display"
			model:PivotTo(point.WorldCFrame)
			model.Parent = ped
			ped:SetAttribute("Occupied", true)
			ped:SetAttribute("FossilId", id)
		end
		-- glow pedestals whose fossil belongs to a completed set
		local cap = ped:FindFirstChild("Cap") :: BasePart?
		if cap and fossil then
			local inSet = table.find(completed, fossil.Set) ~= nil
			local glow = cap:FindFirstChild("SetGlow")
			if inSet and not glow then
				cap.Material = Enum.Material.Neon
				cap.Color = Color3.fromRGB(255, 214, 120)
				local light = Instance.new("PointLight")
				light.Name = "SetGlow"
				light.Range = 14
				light.Brightness = 1.4
				light.Color = Color3.fromRGB(255, 210, 140)
				light.Shadows = false
				light.Parent = cap
			elseif not inSet and glow then
				glow:Destroy()
				cap.Material = Enum.Material.SmoothPlastic
				cap.Color = Color3.fromRGB(232, 190, 104)
			end
		end
	end
	plot:SetAttribute("CompletedSets", #completed)
end

function PlotService.ApplyTheme(plot: Model, prestigeLevel: number)
	local theme = Config.ThemeForLevel(prestigeLevel)
	plot:SetAttribute("Theme", theme.Name)
	local structure = plot:FindFirstChild("Structure")
	if not structure then
		return
	end
	for _, name in { "BackWall", "SideWallLeft", "SideWallRight" } do
		local p = structure:FindFirstChild(name) :: BasePart?
		if p then
			p.Color = theme.Wall
		end
	end
	for _, name in { "BackWallCap", "SideWallCapLeft", "SideWallCapRight", "Lintel" } do
		local p = structure:FindFirstChild(name) :: BasePart?
		if p then
			p.Color = theme.Trim
		end
	end
	local floor = structure:FindFirstChild("Floor") :: BasePart?
	if floor then
		floor.Color = theme.Floor
		floor.Material = theme.FloorMaterial
	end
end

-- VIP Museum Wing: 4 extra pedestals in a roped-off gold area at the front of the plot.
function PlotService.EnsureVipWing(player: Player)
	local plot = owners[player]
	if not plot or plot:FindFirstChild("VipWing") then
		return
	end
	local pedestals = plot:WaitForChild("Pedestals") :: Folder
	local template = pedestals:FindFirstChild("Pedestal_1") :: Model
	local foundation = plot.PrimaryPart :: BasePart
	local cf = foundation.CFrame -- plot frame at y = 0.4
	local wing = Instance.new("Folder")
	wing.Name = "VipWing"
	local carpet = Instance.new("Part")
	carpet.Name = "VipCarpet"
	carpet.Anchored = true
	carpet.Size = Vector3.new(42, 0.12, 9)
	carpet.CFrame = cf * CFrame.new(-3, 0.82, -13)
	carpet.Color = Color3.fromRGB(150, 40, 60)
	carpet.Material = Enum.Material.Fabric
	carpet.CastShadow = false
	carpet.Parent = wing
	local sign = Instance.new("Part")
	sign.Name = "VipSign"
	sign.Anchored = true
	sign.Size = Vector3.new(10, 1.6, 0.3)
	sign.CFrame = cf * CFrame.new(-3, 9.5, 26.5)
	sign.Color = Color3.fromRGB(232, 190, 104)
	sign.Material = Enum.Material.Metal
	sign.Parent = wing
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.LightInfluence = 0
	gui.Parent = sign
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = "VIP WING"
	text.TextScaled = true
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.fromRGB(80, 40, 20)
	text.Parent = gui
	wing.Parent = plot
	for i = 1, Config.VipPedestalCount do
		local ped = template:Clone()
		local index = Config.PedestalCount + i
		ped.Name = "Pedestal_" .. index
		ped:SetAttribute("PedestalIndex", index)
		ped:SetAttribute("Occupied", false)
		ped:SetAttribute("Vip", true)
		local x = -18 + (i - 1) * 10
		ped:PivotTo(cf * CFrame.new(x, 4.6, -13))
		local display = ped:FindFirstChild("Display")
		if display then
			display:Destroy()
		end
		ped.Parent = pedestals
	end
end

local _ = Players
return PlotService
