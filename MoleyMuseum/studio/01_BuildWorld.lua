--!nocheck
--[[
	MOLEY MUSEUM - Pass 2a: World Builder
	=====================================
	Builds the whole static world: a cozy low-poly canyon town at sunset, the spawn plaza,
	6 museum plots with 8 empty pedestals each, the shared 5-layer dig pit, the cleaning table
	and the shovel shop. Every part is named and grouped in folders under Workspace.MoleyMuseum.

	HOW TO RUN
	  1. Open your place in Roblox Studio.
	  2. View > Command Bar.
	  3. Paste this whole file into the Command Bar and press Enter.
	  4. Press Play.

	Safe to re-run: it deletes Workspace.MoleyMuseum and builds it again. Ctrl+Z undoes the build.
	It also removes the template "Baseplate" and "SpawnLocation" parts (they would cover the
	dig pit and the plaza) and replaces any Atmosphere/Sky in Lighting with the sunset look.
]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local recordingId
do
	local ok, id = pcall(function()
		return ChangeHistoryService:TryBeginRecording("Build Moley Museum world")
	end)
	if ok then
		recordingId = id
	end
end

------------------------------------------------------------------------------------------
-- CONFIG
------------------------------------------------------------------------------------------
local CONFIG = {
	Seed = 20261217,
	Ground = { MinX = -220, MaxX = 220, MinZ = -290, MaxZ = 280, Thickness = 4, OuterHalf = 800 },
	Plaza = { Center = Vector3.new(0, 0, 0), Radius = 36 },
	Pit = {
		Center = Vector3.new(0, 0, -150),
		Grid = 10, -- blocks per side
		BlockSize = 5, -- studs
		RowsPerLayer = 2, -- 5 layers x 2 rows = 10 rows = 50 studs deep
		WallThickness = 4,
		FenceHalf = 32,
	},
	Plots = { Size = 56, WestX = -115, EastX = 115, Zs = { -55, 10, 75 } },
	CleaningTable = Vector3.new(-42, 0, -100),
	ShovelShop = Vector3.new(42, 0, -100),
	CanyonX = 205,
	GateZ = 250,
	WaterTower = Vector3.new(-128, 0, 168),
	HouseSpots = {
		Vector3.new(-62, 0, 140), Vector3.new(-36, 0, 182), Vector3.new(38, 0, 176), Vector3.new(66, 0, 138),
		Vector3.new(-100, 0, 210), Vector3.new(102, 0, 214), Vector3.new(-56, 0, 236), Vector3.new(60, 0, 240),
	},
}

local C = {
	Sand = Color3.fromRGB(226, 178, 128),
	SandDark = Color3.fromRGB(196, 146, 104),
	Path = Color3.fromRGB(238, 212, 168),
	PlazaStone = Color3.fromRGB(236, 214, 178),
	PlazaRing = Color3.fromRGB(196, 150, 110),
	PlazaInlay = Color3.fromRGB(204, 112, 78),
	Adobe = { Color3.fromRGB(236, 196, 148), Color3.fromRGB(228, 170, 120), Color3.fromRGB(240, 210, 170), Color3.fromRGB(222, 156, 112) },
	AdobeTrim = Color3.fromRGB(176, 110, 78),
	Wood = Color3.fromRGB(150, 98, 62),
	DarkWood = Color3.fromRGB(96, 62, 42),
	Iron = Color3.fromRGB(88, 84, 92),
	Ivory = Color3.fromRGB(240, 228, 198),
	Marble = Color3.fromRGB(242, 234, 218),
	Gold = Color3.fromRGB(232, 190, 104),
	Teal = Color3.fromRGB(64, 166, 164),
	Cream = Color3.fromRGB(250, 238, 214),
	Red = Color3.fromRGB(214, 84, 70),
	Cactus = Color3.fromRGB(96, 146, 84),
	CactusDark = Color3.fromRGB(74, 120, 70),
	Rock = Color3.fromRGB(170, 104, 74),
	WindowGlow = Color3.fromRGB(255, 196, 120),
	LampGlow = Color3.fromRGB(255, 204, 130),
	LampLight = Color3.fromRGB(255, 176, 104),
	Strata = {
		Color3.fromRGB(206, 112, 70),
		Color3.fromRGB(224, 144, 92),
		Color3.fromRGB(186, 92, 62),
		Color3.fromRGB(236, 178, 120),
		Color3.fromRGB(198, 126, 86),
	},
	Mesa = Color3.fromRGB(186, 108, 82),
	PlotColors = {
		Color3.fromRGB(255, 126, 110), -- Coral
		Color3.fromRGB(64, 186, 180), -- Teal
		Color3.fromRGB(248, 192, 72), -- Gold
		Color3.fromRGB(180, 142, 232), -- Lilac
		Color3.fromRGB(122, 210, 150), -- Mint
		Color3.fromRGB(112, 172, 242), -- Sky
	},
}

-- The five dig layers, top to bottom. 2b reads these names from the folders and attributes.
local LAYERS = {
	{ Name = "Dirt", Color = Color3.fromRGB(124, 84, 54), Material = Enum.Material.Ground, Wall = Color3.fromRGB(102, 68, 44) },
	{ Name = "Clay", Color = Color3.fromRGB(192, 104, 68), Material = Enum.Material.SmoothPlastic, Wall = Color3.fromRGB(158, 82, 54) },
	{ Name = "Crystal", Color = Color3.fromRGB(118, 114, 214), Material = Enum.Material.Ice, Wall = Color3.fromRGB(76, 70, 148) },
	{ Name = "Magma", Color = Color3.fromRGB(214, 86, 38), Material = Enum.Material.CrackedLava, Wall = Color3.fromRGB(68, 40, 34) },
	{ Name = "Void", Color = Color3.fromRGB(42, 28, 60), Material = Enum.Material.SmoothPlastic, Wall = Color3.fromRGB(24, 16, 36) },
}

------------------------------------------------------------------------------------------
-- HELPERS
------------------------------------------------------------------------------------------
local rng = Random.new(CONFIG.Seed)
local function rand(a, b)
	return rng:NextNumber(a, b)
end

local function new(className, parent, props)
	local inst = Instance.new(className)
	if props then
		for key, value in pairs(props) do
			inst[key] = value
		end
	end
	inst.Parent = parent
	return inst
end

local function folder(parent, name)
	return new("Folder", parent, { Name = name })
end

local function model(parent, name)
	return new("Model", parent, { Name = name })
end

-- opts: Class ("Part" | "WedgePart" | "SpawnLocation" | "TrussPart"), Shape (Enum.PartType),
-- plus any other BasePart property (Transparency, CanCollide, CastShadow, ...).
local function block(parent, name, size, cf, color, material, opts)
	local p = Instance.new((opts and opts.Class) or "Part")
	p.Name = name
	if opts and opts.Shape then
		p.Shape = opts.Shape
	end
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if opts then
		for key, value in pairs(opts) do
			if key ~= "Class" and key ~= "Shape" then
				p[key] = value
			end
		end
	end
	p.Parent = parent
	return p
end

local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's X axis to vertical

-- Vertical cylinder centred on cf.
local function cyl(parent, name, height, diameter, cf, color, material, opts)
	opts = opts or {}
	opts.Shape = Enum.PartType.Cylinder
	return block(parent, name, Vector3.new(height, diameter, diameter), cf * UPRIGHT, color, material, opts)
end

-- Horizontal cylinder whose axis follows cf's X axis.
local function hcyl(parent, name, length, diameter, cf, color, material, opts)
	opts = opts or {}
	opts.Shape = Enum.PartType.Cylinder
	return block(parent, name, Vector3.new(length, diameter, diameter), cf, color, material, opts)
end

local function ball(parent, name, diameter, cf, color, material, opts)
	opts = opts or {}
	opts.Shape = Enum.PartType.Ball
	return block(parent, name, Vector3.new(diameter, diameter, diameter), cf, color, material, opts)
end

local function wedge(parent, name, size, cf, color, material, opts)
	opts = opts or {}
	opts.Class = "WedgePart"
	return block(parent, name, size, cf, color, material, opts)
end

-- Invisible, non-colliding marker part that later passes (2b/2c/3) look up by name.
local function marker(parent, name, cf, size)
	return block(parent, name, size or Vector3.new(2, 2, 2), cf, Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, {
		Transparency = 1,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		CastShadow = false,
	})
end

local function sign(part, text, face, textColor)
	local gui = new("SurfaceGui", part, {
		Name = "SignGui",
		Face = face or Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 40,
		LightInfluence = 0,
		MaxDistance = 220,
	})
	new("TextLabel", gui, {
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = text,
		TextScaled = true,
		Font = Enum.Font.FredokaOne,
		TextColor3 = textColor or C.Cream,
		TextStrokeColor3 = C.DarkWood,
		TextStrokeTransparency = 0.4,
	})
	return gui
end

local function light(parent, range, brightness)
	return new("PointLight", parent, {
		Name = "Glow",
		Range = range or 18,
		Brightness = brightness or 1.6,
		Color = C.LampLight,
		Shadows = false,
	})
end

local function lampPost(parent, name, pos, height)
	local m = model(parent, name)
	local post = cyl(m, "Post", height, 0.8, CFrame.new(pos + Vector3.new(0, height / 2, 0)), C.DarkWood, Enum.Material.Wood)
	block(m, "Arm", Vector3.new(0.4, 0.4, 2.4), CFrame.new(pos + Vector3.new(0, height - 0.4, -1)), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
	local lantern = block(m, "Lantern", Vector3.new(1.6, 2, 1.6), CFrame.new(pos + Vector3.new(0, height - 1.6, -2)), C.LampGlow, Enum.Material.Neon, { CastShadow = false })
	block(m, "LanternCap", Vector3.new(2.2, 0.5, 2.2), CFrame.new(pos + Vector3.new(0, height - 0.35, -2)), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
	light(lantern, 20, 1.5)
	m.PrimaryPart = post
	return m
end

local function lookFlat(from, to)
	return CFrame.lookAt(from, Vector3.new(to.X, from.Y, to.Z))
end

------------------------------------------------------------------------------------------
-- CLEAN UP
------------------------------------------------------------------------------------------
do
	local existing = Workspace:FindFirstChild("MoleyMuseum")
	if existing then
		existing:Destroy()
	end
	for _, templateName in { "Baseplate", "SpawnLocation" } do
		local inst = Workspace:FindFirstChild(templateName)
		if inst and inst:IsA("BasePart") then
			inst:Destroy()
		end
	end
end

local root = folder(Workspace, "MoleyMuseum")
root:SetAttribute("BuildPass", "2a")
root:SetAttribute("BuildVersion", 1)

------------------------------------------------------------------------------------------
-- LIGHTING: warm canyon sunset
------------------------------------------------------------------------------------------
do
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") or child:IsA("Sky") or string.sub(child.Name, 1, 12) == "MoleyMuseum_" then
			child:Destroy()
		end
	end
	Lighting.ClockTime = 17.65
	Lighting.GeographicLatitude = 38
	Lighting.Brightness = 2.4
	Lighting.Ambient = Color3.fromRGB(96, 72, 84)
	Lighting.OutdoorAmbient = Color3.fromRGB(160, 118, 104)
	Lighting.ColorShift_Top = Color3.fromRGB(255, 176, 120)
	Lighting.ColorShift_Bottom = Color3.fromRGB(120, 70, 90)
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.3

	new("Atmosphere", Lighting, {
		Name = "MoleyMuseum_Atmosphere",
		Density = 0.34,
		Offset = 0.12,
		Color = Color3.fromRGB(255, 192, 150),
		Decay = Color3.fromRGB(184, 104, 112),
		Glare = 0.45,
		Haze = 1.8,
	})
	new("Sky", Lighting, { Name = "MoleyMuseum_Sky", SunAngularSize = 16, MoonAngularSize = 9, StarCount = 1800 })
	new("BloomEffect", Lighting, { Name = "MoleyMuseum_Bloom", Intensity = 0.55, Size = 26, Threshold = 1.7 })
	new("ColorCorrectionEffect", Lighting, {
		Name = "MoleyMuseum_ColorCorrection",
		Saturation = 0.12,
		Contrast = 0.06,
		Brightness = 0.02,
		TintColor = Color3.fromRGB(255, 242, 230),
	})
	new("SunRaysEffect", Lighting, { Name = "MoleyMuseum_SunRays", Intensity = 0.07, Spread = 0.55 })
end

------------------------------------------------------------------------------------------
-- ENVIRONMENT: ground, canyon walls, mesas, rocks, cacti
------------------------------------------------------------------------------------------
local env = folder(root, "Environment")

-- Keep-out rectangles {minX, maxX, minZ, maxZ} so random props never land on gameplay areas.
local KEEP_OUT = {
	{ -40, 40, -40, 40 }, -- plaza
	{ -40, 40, -190, 40 }, -- pit, north path, mine cart
	{ -62, -22, -115, -85 }, -- cleaning table
	{ 22, 62, -115, -85 }, -- shovel shop
	{ -150, -70, -90, 110 }, -- west plots + walkway
	{ 70, 150, -90, 110 }, -- east plots + walkway
	{ -20, 20, 30, 290 }, -- south road + gate
}
for _, spot in CONFIG.HouseSpots do
	table.insert(KEEP_OUT, { spot.X - 14, spot.X + 14, spot.Z - 12, spot.Z + 12 })
end
table.insert(KEEP_OUT, { CONFIG.WaterTower.X - 8, CONFIG.WaterTower.X + 8, CONFIG.WaterTower.Z - 8, CONFIG.WaterTower.Z + 8 })
local function isFree(x, z, pad)
	pad = pad or 4
	for _, r in KEEP_OUT do
		if x > r[1] - pad and x < r[2] + pad and z > r[3] - pad and z < r[4] + pad then
			return false
		end
	end
	return true
end

-- Ground (four slabs around the pit hole) + an outer ring of desert floor.
do
	local g = folder(env, "Ground")
	local G = CONFIG.Ground
	local pit = CONFIG.Pit
	local hole = pit.Grid * pit.BlockSize / 2 + pit.WallThickness -- 29
	local px, pz = pit.Center.X, pit.Center.Z
	local y = -G.Thickness / 2
	local function slab(name, minX, maxX, minZ, maxZ, color)
		block(g, name, Vector3.new(maxX - minX, G.Thickness, maxZ - minZ), CFrame.new((minX + maxX) / 2, y, (minZ + maxZ) / 2), color, Enum.Material.Sand)
	end
	slab("Ground_North", G.MinX, G.MaxX, G.MinZ, pz - hole, C.Sand)
	slab("Ground_South", G.MinX, G.MaxX, pz + hole, G.MaxZ, C.Sand)
	slab("Ground_West", G.MinX, px - hole, pz - hole, pz + hole, C.Sand)
	slab("Ground_East", px + hole, G.MaxX, pz - hole, pz + hole, C.Sand)

	local O = G.OuterHalf
	local function outer(name, minX, maxX, minZ, maxZ)
		block(g, name, Vector3.new(maxX - minX, G.Thickness, maxZ - minZ), CFrame.new((minX + maxX) / 2, y, (minZ + maxZ) / 2), C.SandDark, Enum.Material.Sand, { CastShadow = false })
	end
	outer("Desert_North", -O, O, -O, G.MinZ)
	outer("Desert_South", -O, O, G.MaxZ, O)
	outer("Desert_West", -O, G.MinX, G.MinZ, G.MaxZ)
	outer("Desert_East", G.MaxX, O, G.MinZ, G.MaxZ)
end

-- Canyon walls: stacked, slightly twisted sandstone columns with a slope at the foot.
do
	local walls = folder(env, "CanyonWalls")
	local index = 0
	local function column(pos, inward, along, across)
		index += 1
		local m = model(walls, string.format("CanyonColumn_%02d", index))
		local base = CFrame.lookAt(pos, pos + inward) * CFrame.Angles(0, math.rad(rand(-6, 6)), 0)
		local y = 0
		local tiers = { rand(30, 46), rand(22, 36), rand(10, 24) }
		for tier, height in tiers do
			local shrink = (tier - 1) * rand(3, 7)
			block(m, "Tier_" .. tier, Vector3.new(along - shrink, height, across - shrink * 0.7),
				base * CFrame.new(rand(-1.5, 1.5), y + height / 2, shrink * 0.4) * CFrame.Angles(0, math.rad(rand(-4, 4)), 0),
				C.Strata[(index + tier) % #C.Strata + 1], Enum.Material.Sandstone)
			y += height
		end
		-- Scree slope on the inner side; WedgePart front (-Z) faces inward so it slopes down into the canyon.
		local slopeHeight = tiers[1] * rand(0.45, 0.7)
		wedge(m, "Slope", Vector3.new(along * 0.92, slopeHeight, rand(12, 18)),
			base * CFrame.new(0, slopeHeight / 2, -(across / 2 + 7)), C.Strata[index % #C.Strata + 1], Enum.Material.Sandstone)
	end

	local X = CONFIG.CanyonX
	for z = -280, 280, 36 do
		column(Vector3.new(-X + rand(-4, 4), 0, z + rand(-4, 4)), Vector3.new(1, 0, 0), rand(38, 46), rand(26, 34))
		column(Vector3.new(X + rand(-4, 4), 0, z + rand(-4, 4)), Vector3.new(-1, 0, 0), rand(38, 46), rand(26, 34))
	end
	for x = -170, 170, 34 do
		column(Vector3.new(x + rand(-3, 3), 0, -290 + rand(-3, 3)), Vector3.new(0, 0, 1), rand(36, 44), rand(26, 32))
		if math.abs(x) > 30 then -- leave the canyon mouth open behind the gate
			column(Vector3.new(x + rand(-3, 3), 0, 282 + rand(-3, 3)), Vector3.new(0, 0, -1), rand(36, 44), rand(26, 32))
		end
	end
end

-- Distant mesas for a layered sunset silhouette.
do
	local mesas = folder(env, "Mesas")
	local spots = {
		Vector3.new(-320, 0, -180), Vector3.new(-330, 0, 40), Vector3.new(-310, 0, 230),
		Vector3.new(320, 0, -220), Vector3.new(335, 0, 10), Vector3.new(315, 0, 210),
		Vector3.new(-120, 0, -430), Vector3.new(150, 0, -440), Vector3.new(-170, 0, 420), Vector3.new(190, 0, 410),
	}
	for i, pos in spots do
		local m = model(mesas, "Mesa_" .. i)
		local w, d, h = rand(80, 130), rand(70, 110), rand(50, 85)
		local cf = CFrame.new(pos) * CFrame.Angles(0, math.rad(rand(0, 90)), 0)
		block(m, "Base", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), C.Mesa, Enum.Material.Sandstone, { CastShadow = false })
		local h2 = rand(16, 30)
		block(m, "Top", Vector3.new(w * rand(0.5, 0.75), h2, d * rand(0.5, 0.75)), cf * CFrame.new(rand(-8, 8), h + h2 / 2, rand(-8, 8)), C.Strata[i % #C.Strata + 1], Enum.Material.Sandstone, { CastShadow = false })
	end
end

-- Random scatter zones {minX, maxX, minZ, maxZ}
local SCATTER_ZONES = {
	{ -188, -150, -270, 265 },
	{ 150, 188, -270, 265 },
	{ -150, -40, 115, 265 },
	{ 40, 150, 115, 265 },
	{ -150, 150, -272, -195 },
}
local function scatterPoint()
	for _ = 1, 40 do
		local zone = SCATTER_ZONES[rng:NextInteger(1, #SCATTER_ZONES)]
		local x, z = rand(zone[1], zone[2]), rand(zone[3], zone[4])
		if isFree(x, z, 6) then
			return Vector3.new(x, 0, z)
		end
	end
	return nil
end

do
	local rocks = folder(env, "Rocks")
	for i = 1, 26 do
		local pos = scatterPoint()
		if pos then
			local s = rand(3, 9)
			block(rocks, "Rock_" .. i, Vector3.new(s * rand(0.8, 1.4), s * rand(0.5, 0.9), s * rand(0.8, 1.3)),
				CFrame.new(pos + Vector3.new(0, s * 0.25, 0)) * CFrame.Angles(math.rad(rand(-12, 12)), math.rad(rand(0, 180)), math.rad(rand(-12, 12))),
				C.Rock:Lerp(C.SandDark, rand(0, 0.4)), Enum.Material.Sandstone)
		end
	end

	local cacti = folder(env, "Cacti")
	for i = 1, 16 do
		local pos = scatterPoint()
		if pos then
			local m = model(cacti, "Cactus_" .. i)
			local h = rand(6, 11)
			local trunk = cyl(m, "Trunk", h, 1.8, CFrame.new(pos + Vector3.new(0, h / 2, 0)), C.Cactus, Enum.Material.SmoothPlastic)
			ball(m, "TrunkTop", 1.8, CFrame.new(pos + Vector3.new(0, h, 0)), C.Cactus, Enum.Material.SmoothPlastic)
			local yaw = CFrame.Angles(0, math.rad(rand(0, 360)), 0)
			for armIndex, side in { 1, -1 } do
				if armIndex == 1 or rng:NextNumber() > 0.4 then
					local armY = h * rand(0.4, 0.65)
					local armUp = rand(2, 3.5)
					local base = CFrame.new(pos) * yaw
					hcyl(m, "ArmOut_" .. armIndex, 2.2, 1.2, base * CFrame.new(side * 1.6, armY, 0), C.CactusDark, Enum.Material.SmoothPlastic)
					cyl(m, "ArmUp_" .. armIndex, armUp, 1.2, base * CFrame.new(side * 2.6, armY + armUp / 2, 0), C.CactusDark, Enum.Material.SmoothPlastic)
					ball(m, "ArmTop_" .. armIndex, 1.2, base * CFrame.new(side * 2.6, armY + armUp, 0), C.CactusDark, Enum.Material.SmoothPlastic)
				end
			end
			m.PrimaryPart = trunk
		end
	end
end

------------------------------------------------------------------------------------------
-- PATHS
------------------------------------------------------------------------------------------
do
	local paths = folder(root, "Paths")
	local function path(name, minX, maxX, minZ, maxZ)
		block(paths, name, Vector3.new(maxX - minX, 0.2, maxZ - minZ), CFrame.new((minX + maxX) / 2, 0.1, (minZ + maxZ) / 2), C.Path, Enum.Material.SmoothPlastic, { CastShadow = false })
	end
	path("Path_ToPit", -6, 6, -120, -34)
	path("Path_ToCleaningTable", -36, -6, -104, -96)
	path("Path_ToShovelShop", 6, 36, -104, -96)
	path("Path_ToWestMuseums", -72, -34, 4, 16)
	path("Path_ToEastMuseums", 34, 72, 4, 16)
	path("Walkway_West", -84, -72, -88, 108)
	path("Walkway_East", 72, 84, -88, 108)
	path("Road_South", -7, 7, 34, CONFIG.GateZ + 10)
end

------------------------------------------------------------------------------------------
-- SPAWN PLAZA
------------------------------------------------------------------------------------------
local plaza = folder(root, "SpawnPlaza")
do
	local center = CONFIG.Plaza.Center
	local R = CONFIG.Plaza.Radius
	local floor = folder(plaza, "Floor")
	cyl(floor, "PlazaRing", 0.4, R * 2 + 6, CFrame.new(center + Vector3.new(0, 0.2, 0)), C.PlazaRing, Enum.Material.SmoothPlastic)
	cyl(floor, "PlazaFloor", 0.6, R * 2, CFrame.new(center + Vector3.new(0, 0.3, 0)), C.PlazaStone, Enum.Material.SmoothPlastic)
	cyl(floor, "PlazaInlay", 0.7, 30, CFrame.new(center + Vector3.new(0, 0.35, 0)), C.PlazaInlay, Enum.Material.SmoothPlastic)
	cyl(floor, "PlazaInlayCenter", 0.75, 22, CFrame.new(center + Vector3.new(0, 0.375, 0)), C.PlazaStone, Enum.Material.SmoothPlastic)

	-- Players spawn facing north, toward the dig pit.
	local spawn = block(plaza, "SpawnLocation", Vector3.new(10, 1, 10), CFrame.new(center + Vector3.new(0, 1.25, 6)), C.Gold, Enum.Material.SmoothPlastic, {
		Class = "SpawnLocation",
		Duration = 0,
		Neutral = true,
		AllowTeamChangeOnTouch = false,
	})
	spawn:SetAttribute("Role", "PlayerSpawn")

	-- Giant fossil bone sculpture at the south side of the plaza.
	local sculpture = model(plaza, "BoneSculpture")
	local sPos = center + Vector3.new(0, 0.6, 24)
	cyl(sculpture, "Base", 2, 11, CFrame.new(sPos + Vector3.new(0, 1, 0)), C.PlazaRing, Enum.Material.Sandstone)
	cyl(sculpture, "BaseTop", 0.6, 9, CFrame.new(sPos + Vector3.new(0, 2.3, 0)), C.Gold, Enum.Material.SmoothPlastic)
	cyl(sculpture, "Support", 4.5, 1.2, CFrame.new(sPos + Vector3.new(0, 4.6, 0)), C.DarkWood, Enum.Material.Wood)
	local boneCF = CFrame.new(sPos + Vector3.new(0, 8, 0)) * CFrame.Angles(0, 0, math.rad(14))
	hcyl(sculpture, "BoneShaft", 12, 2.6, boneCF, C.Ivory, Enum.Material.SmoothPlastic)
	for _, ex in { -6, 6 } do
		for _, ey in { -1, 1 } do
			ball(sculpture, string.format("BoneKnob_%s_%s", ex < 0 and "Left" or "Right", ey < 0 and "Low" or "High"), 3.4, boneCF * CFrame.new(ex, ey * 1.1, 0), C.Ivory, Enum.Material.SmoothPlastic)
		end
	end
	local plaque = block(sculpture, "Plaque", Vector3.new(5, 1.4, 0.3), CFrame.new(sPos + Vector3.new(0, 1.2, -5.6)), C.DarkWood, Enum.Material.Wood)
	sign(plaque, "MOLEY MUSEUM", Enum.NormalId.Front)
	sculpture.PrimaryPart = sculpture:FindFirstChild("Base")

	-- Lamps on the diagonals, benches flanking them (paths leave N/E/S/W open).
	local lamps = folder(plaza, "Lamps")
	for i, deg in { 45, 135, 225, 315 } do
		local a = math.rad(deg)
		lampPost(lamps, "Lamp_" .. i, center + Vector3.new(math.cos(a) * (R - 3), 0.6, math.sin(a) * (R - 3)), 9)
	end
	local benches = folder(plaza, "Benches")
	for i, deg in { 25, 65, 115, 155, 205, 245, 295, 335 } do
		local a = math.rad(deg)
		local pos = center + Vector3.new(math.cos(a) * (R - 4), 0.6, math.sin(a) * (R - 4))
		local cf = lookFlat(pos, center)
		local m = model(benches, "Bench_" .. i)
		local seat = block(m, "Seat", Vector3.new(6, 0.5, 2), cf * CFrame.new(0, 1.75, 0), C.Wood, Enum.Material.Wood)
		block(m, "Back", Vector3.new(6, 1.8, 0.4), cf * CFrame.new(0, 3, 0.9), C.Wood, Enum.Material.Wood)
		block(m, "LegLeft", Vector3.new(0.6, 1.5, 1.8), cf * CFrame.new(-2.4, 0.75, 0), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
		block(m, "LegRight", Vector3.new(0.6, 1.5, 1.8), cf * CFrame.new(2.4, 0.75, 0), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
		m.PrimaryPart = seat
	end

	-- Signpost facing the spawn.
	local post = model(plaza, "Signpost")
	local pPos = center + Vector3.new(11, 0.6, -14)
	cyl(post, "Pole", 9, 0.7, CFrame.new(pPos + Vector3.new(0, 4.5, 0)), C.DarkWood, Enum.Material.Wood)
	local faceSpawn = lookFlat(pPos, center + Vector3.new(0, 0, 30))
	local boards = {
		{ "Board_DigPit", "DIG PIT  ↑", 7.6 },
		{ "Board_Museums", "← MUSEUMS →", 6.0 },
		{ "Board_Shops", "SHOP · CLEANING ↑", 4.4 },
	}
	for _, b in boards do
		local board = block(post, b[1], Vector3.new(7, 1.3, 0.3), faceSpawn * CFrame.new(0, b[3], -0.5), C.Wood, Enum.Material.Wood)
		sign(board, b[2], Enum.NormalId.Front)
	end
	post.PrimaryPart = post:FindFirstChild("Pole")
end

------------------------------------------------------------------------------------------
-- DIG PIT: 10 x 10 x 10 blocks, 5 layers of 2 rows each
------------------------------------------------------------------------------------------
local digPit = folder(root, "DigPit")
do
	local P = CONFIG.Pit
	local half = P.Grid * P.BlockSize / 2 -- 25
	local depth = P.Grid * P.BlockSize -- 50 (Grid rows deep)
	local rows = #LAYERS * P.RowsPerLayer
	local layerDepth = P.RowsPerLayer * P.BlockSize
	local cx, cz = P.Center.X, P.Center.Z
	local wt = P.WallThickness

	-- If the place came from a terrain template, carve terrain out of the pit volume.
	Workspace.Terrain:FillBlock(CFrame.new(cx, -depth / 2, cz), Vector3.new(P.Grid * P.BlockSize + wt * 2 + 2, depth + wt * 2, P.Grid * P.BlockSize + wt * 2 + 2), Enum.Material.Air)

	digPit:SetAttribute("Grid", P.Grid)
	digPit:SetAttribute("BlockSize", P.BlockSize)
	digPit:SetAttribute("Rows", rows)
	digPit:SetAttribute("RowsPerLayer", P.RowsPerLayer)
	digPit:SetAttribute("Origin", Vector3.new(cx - half, 0, cz - half)) -- top north-west corner of the grid

	-- Strata walls, one ring per layer, so the pit sides show Dirt > Clay > Crystal > Magma > Void.
	local walls = folder(digPit, "Walls")
	for i, layer in LAYERS do
		local top = -(i - 1) * layerDepth
		local bottom = -i * layerDepth
		if i == 1 then
			top = 0.4 -- small curb above ground level
		end
		if i == #LAYERS then
			bottom = -depth - wt
		end
		local h = top - bottom
		local y = (top + bottom) / 2
		local mat = (layer.Name == "Magma") and Enum.Material.Basalt or Enum.Material.Slate
		block(walls, "Wall_North_" .. layer.Name, Vector3.new(P.Grid * P.BlockSize + wt * 2, h, wt), CFrame.new(cx, y, cz - half - wt / 2), layer.Wall, mat)
		block(walls, "Wall_South_" .. layer.Name, Vector3.new(P.Grid * P.BlockSize + wt * 2, h, wt), CFrame.new(cx, y, cz + half + wt / 2), layer.Wall, mat)
		block(walls, "Wall_West_" .. layer.Name, Vector3.new(wt, h, P.Grid * P.BlockSize), CFrame.new(cx - half - wt / 2, y, cz), layer.Wall, mat)
		block(walls, "Wall_East_" .. layer.Name, Vector3.new(wt, h, P.Grid * P.BlockSize), CFrame.new(cx + half + wt / 2, y, cz), layer.Wall, mat)
	end
	block(digPit, "Bedrock", Vector3.new(P.Grid * P.BlockSize + wt * 2, wt, P.Grid * P.BlockSize + wt * 2), CFrame.new(cx, -depth - wt / 2, cz), Color3.fromRGB(20, 14, 28), Enum.Material.Basalt)

	-- Climbing ladders on each inner wall.
	local ladders = folder(digPit, "Ladders")
	local trussProps = { Class = "TrussPart", CastShadow = false }
	block(ladders, "Ladder_North", Vector3.new(2, depth, 2), CFrame.new(cx, -depth / 2, cz - half), C.Wood, Enum.Material.Wood, trussProps)
	block(ladders, "Ladder_South", Vector3.new(2, depth, 2), CFrame.new(cx, -depth / 2, cz + half), C.Wood, Enum.Material.Wood, { Class = "TrussPart", CastShadow = false })
	block(ladders, "Ladder_West", Vector3.new(2, depth, 2), CFrame.new(cx - half, -depth / 2, cz), C.Wood, Enum.Material.Wood, { Class = "TrussPart", CastShadow = false })
	block(ladders, "Ladder_East", Vector3.new(2, depth, 2), CFrame.new(cx + half, -depth / 2, cz), C.Wood, Enum.Material.Wood, { Class = "TrussPart", CastShadow = false })

	-- Layer decorations hidden in the walls; they show once players dig down to them.
	local decor = folder(digPit, "LayerDecor")
	local function wallSpot(side, along, y)
		-- returns a CFrame sitting on the inner face of a wall, facing into the pit
		if side == 1 then
			return CFrame.lookAt(Vector3.new(cx + along, y, cz - half), Vector3.new(cx + along, y, cz))
		elseif side == 2 then
			return CFrame.lookAt(Vector3.new(cx + along, y, cz + half), Vector3.new(cx + along, y, cz))
		elseif side == 3 then
			return CFrame.lookAt(Vector3.new(cx - half, y, cz + along), Vector3.new(cx, y, cz + along))
		end
		return CFrame.lookAt(Vector3.new(cx + half, y, cz + along), Vector3.new(cx, y, cz + along))
	end
	local crystalY = -(2.5) * layerDepth -- middle of layer 3
	local magmaY = -(3.5) * layerDepth
	local voidY = -(4.5) * layerDepth
	for i = 1, 8 do
		local side = (i - 1) % 4 + 1
		local cf = wallSpot(side, rand(-18, 18), crystalY + rand(-3, 3))
		local shard = block(decor, "CrystalShard_" .. i, Vector3.new(1.2, rand(2.5, 4), 1.2), cf * CFrame.new(0, 0, -0.4) * CFrame.Angles(math.rad(rand(-35, -15)), 0, math.rad(rand(-20, 20))),
			(i % 2 == 0) and Color3.fromRGB(150, 220, 255) or Color3.fromRGB(190, 140, 255), Enum.Material.Neon, { CastShadow = false, CanCollide = false })
		if i <= 2 then
			light(shard, 22, 1.2).Color = Color3.fromRGB(170, 170, 255)
		end
	end
	for i = 1, 4 do
		local cf = wallSpot(i, rand(-14, 14), magmaY + rand(-2, 2))
		local vein = block(decor, "MagmaVein_" .. i, Vector3.new(rand(8, 14), 0.6, 0.3), cf * CFrame.new(0, 0, -0.1) * CFrame.Angles(0, 0, math.rad(rand(-25, 25))),
			Color3.fromRGB(255, 122, 40), Enum.Material.Neon, { CastShadow = false, CanCollide = false })
		if i <= 2 then
			light(vein, 22, 1.4).Color = Color3.fromRGB(255, 120, 60)
		end
	end
	for i = 1, 8 do
		local cf = wallSpot((i - 1) % 4 + 1, rand(-20, 20), voidY + rand(-4, 4))
		local speck = ball(decor, "VoidSpeck_" .. i, rand(0.5, 0.9), cf * CFrame.new(0, 0, -0.2), Color3.fromRGB(200, 120, 255), Enum.Material.Neon, { CastShadow = false, CanCollide = false })
		if i <= 2 then
			light(speck, 20, 1).Color = Color3.fromRGB(170, 100, 255)
		end
	end

	-- The blocks themselves.
	local blocksFolder = folder(digPit, "Blocks")
	local layerFolders = {}
	for i, layer in LAYERS do
		layerFolders[i] = folder(blocksFolder, string.format("Layer_%d_%s", i, layer.Name))
	end
	local bs = P.BlockSize
	local blockSize = Vector3.new(bs, bs, bs)
	for row = 1, rows do
		local layerIndex = math.ceil(row / P.RowsPerLayer)
		local layer = LAYERS[layerIndex]
		local y = -(row - 0.5) * bs
		for gx = 1, P.Grid do
			for gz = 1, P.Grid do
				local b = block(layerFolders[layerIndex], string.format("Block_%d_%d_%d", gx, gz, row), blockSize,
					CFrame.new(cx - half + (gx - 0.5) * bs, y, cz - half + (gz - 0.5) * bs),
					layer.Color:Lerp(Color3.new(0, 0, 0), rand(0, 0.12)), layer.Material, { CastShadow = false })
				b:SetAttribute("Layer", layer.Name)
				b:SetAttribute("LayerIndex", layerIndex)
				b:SetAttribute("Row", row)
				b:SetAttribute("GridX", gx)
				b:SetAttribute("GridZ", gz)
			end
		end
	end

	-- Rim: fence with an entrance gap facing the plaza, corner lanterns, entrance arch.
	local rim = folder(digPit, "Rim")
	local fence = folder(rim, "Fence")
	local F = P.FenceHalf
	local gap = 6
	local postStep = 8
	local function fenceSide(sideName, fixedAxis, fixedValue)
		for t = -F, F, postStep do
			local isGapPost = sideName == "South" and math.abs(t) < gap
			local pos = (fixedAxis == "z") and Vector3.new(cx + t, 0, fixedValue) or Vector3.new(fixedValue, 0, cz + t)
			if not isGapPost then
				block(fence, string.format("Post_%s_%d", sideName, t), Vector3.new(0.8, 4, 0.8), CFrame.new(pos + Vector3.new(0, 2, 0)), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
			end
			if t < F then
				local mid = t + postStep / 2
				if not (sideName == "South" and math.abs(mid) < gap + postStep / 2) then
					for railIndex, ry in { 1.5, 3.2 } do
						local midPos = (fixedAxis == "z") and Vector3.new(cx + mid, ry, fixedValue) or Vector3.new(fixedValue, ry, cz + mid)
						local size = (fixedAxis == "z") and Vector3.new(postStep, 0.4, 0.3) or Vector3.new(0.3, 0.4, postStep)
						block(fence, string.format("Rail_%s_%d_%d", sideName, t, railIndex), size, CFrame.new(midPos), C.Wood, Enum.Material.Wood, { CastShadow = false })
					end
				end
			end
		end
	end
	fenceSide("North", "z", cz - F)
	fenceSide("South", "z", cz + F)
	fenceSide("West", "x", cx - F)
	fenceSide("East", "x", cx + F)

	local lanterns = folder(rim, "Lanterns")
	local cornerIndex = 0
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			cornerIndex += 1
			lampPost(lanterns, "CornerLamp_" .. cornerIndex, Vector3.new(cx + sx * (F + 2), 0, cz + sz * (F + 2)), 8)
		end
	end

	local arch = model(rim, "EntranceArch")
	local archZ = cz + F + 1
	block(arch, "PillarLeft", Vector3.new(1.6, 11, 1.6), CFrame.new(cx - 9, 5.5, archZ), C.DarkWood, Enum.Material.Wood)
	block(arch, "PillarRight", Vector3.new(1.6, 11, 1.6), CFrame.new(cx + 9, 5.5, archZ), C.DarkWood, Enum.Material.Wood)
	local beam = block(arch, "SignBeam", Vector3.new(21, 2.6, 0.8), CFrame.new(cx, 11.6, archZ), C.Wood, Enum.Material.Wood)
	sign(beam, "THE DIG PIT", Enum.NormalId.Back) -- Back face points south, toward the plaza
	arch.PrimaryPart = beam

	-- Decorative mine cart beside the path.
	local cart = model(rim, "MineCart")
	local cartPos = Vector3.new(cx - 16, 0, cz + F + 8)
	block(cart, "RailA", Vector3.new(16, 0.3, 0.3), CFrame.new(cartPos + Vector3.new(0, 0.15, -1.4)), C.Iron, Enum.Material.Metal, { CastShadow = false })
	block(cart, "RailB", Vector3.new(16, 0.3, 0.3), CFrame.new(cartPos + Vector3.new(0, 0.15, 1.4)), C.Iron, Enum.Material.Metal, { CastShadow = false })
	local tub = block(cart, "Tub", Vector3.new(4.6, 2.4, 3.4), CFrame.new(cartPos + Vector3.new(0, 2.2, 0)), C.Iron, Enum.Material.CorrodedMetal)
	for i, off in { Vector3.new(-1.5, 0.8, -1.4), Vector3.new(1.5, 0.8, -1.4), Vector3.new(-1.5, 0.8, 1.4), Vector3.new(1.5, 0.8, 1.4) } do
		hcyl(cart, "Wheel_" .. i, 0.4, 1.4, CFrame.new(cartPos + off) * CFrame.Angles(0, math.rad(90), 0), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
	end
	block(cart, "DirtLoad", Vector3.new(4, 0.6, 2.8), CFrame.new(cartPos + Vector3.new(0, 3.3, 0)), LAYERS[1].Color, Enum.Material.Ground, { CastShadow = false })
	cart.PrimaryPart = tub

	marker(digPit, "SurfacePoint", CFrame.new(cx, 3, cz + F + 6)) -- where a "back to surface" button sends players
end

------------------------------------------------------------------------------------------
-- CLEANING TABLE
------------------------------------------------------------------------------------------
do
	local pos = CONFIG.CleaningTable
	local m = model(root, "CleaningTable")
	m:SetAttribute("Interaction", "Clean")
	local cf = lookFlat(pos, Vector3.new(0, 0, pos.Z)) -- front (-Z) faces the north path
	local top = block(m, "Tabletop", Vector3.new(14, 1, 7), cf * CFrame.new(0, 3.5, 0), C.Wood, Enum.Material.WoodPlanks)
	for i, off in { Vector3.new(-6.2, 1.5, -2.8), Vector3.new(6.2, 1.5, -2.8), Vector3.new(-6.2, 1.5, 2.8), Vector3.new(6.2, 1.5, 2.8) } do
		block(m, "Leg_" .. i, Vector3.new(0.8, 3, 0.8), cf * CFrame.new(off), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
	end
	block(m, "Cloth", Vector3.new(11, 0.1, 5), cf * CFrame.new(-0.5, 4.05, 0), C.Teal, Enum.Material.Fabric, { CastShadow = false })
	-- Brushes
	for i, x in { 3.2, 4.4 } do
		block(m, "BrushHandle_" .. i, Vector3.new(0.3, 0.3, 2), cf * CFrame.new(x, 4.25, 0.5) * CFrame.Angles(0, math.rad(15 * i), 0), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
		block(m, "BrushBristles_" .. i, Vector3.new(0.7, 0.4, 0.8), cf * CFrame.new(x + 0.25 * i, 4.3, -0.7) * CFrame.Angles(0, math.rad(15 * i), 0), C.Gold, Enum.Material.Fabric, { CastShadow = false })
	end
	-- Water bucket
	cyl(m, "Bucket", 1.4, 1.6, cf * CFrame.new(-5.6, 4.7, 1.8), C.Iron, Enum.Material.Metal, { CastShadow = false })
	cyl(m, "BucketWater", 0.1, 1.3, cf * CFrame.new(-5.6, 5.35, 1.8), Color3.fromRGB(110, 180, 220), Enum.Material.SmoothPlastic, { CastShadow = false })
	-- Work lamp
	local lampHead = block(m, "WorkLamp", Vector3.new(0.9, 0.9, 0.9), cf * CFrame.new(-4.2, 6.2, 2.2), C.LampGlow, Enum.Material.Neon, { CastShadow = false })
	block(m, "WorkLampStand", Vector3.new(0.25, 1.8, 0.25), cf * CFrame.new(-4.2, 4.9, 2.2), C.Iron, Enum.Material.Metal, { CastShadow = false })
	light(lampHead, 14, 1.2)
	-- Canopy: four poles and a peaked fabric roof
	for i, off in { Vector3.new(-8, 5, -5), Vector3.new(8, 5, -5), Vector3.new(-8, 5, 5), Vector3.new(8, 5, 5) } do
		cyl(m, "CanopyPole_" .. i, 10, 0.6, cf * CFrame.new(off), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
	end
	wedge(m, "RoofFront", Vector3.new(18, 2.5, 5.6), cf * CFrame.new(0, 11.25, -2.8), C.Teal, Enum.Material.Fabric)
	wedge(m, "RoofBack", Vector3.new(18, 2.5, 5.6), cf * CFrame.new(0, 11.25, 2.8) * CFrame.Angles(0, math.rad(180), 0), C.Cream, Enum.Material.Fabric)
	local board = block(m, "SignBoard", Vector3.new(10, 1.6, 0.3), cf * CFrame.new(0, 8.8, -5.4), C.Wood, Enum.Material.Wood, { CastShadow = false })
	sign(board, "CLEANING TABLE", Enum.NormalId.Front)
	marker(m, "InteractPoint", cf * CFrame.new(0, 2.5, -5), Vector3.new(4, 4, 2))
	marker(m, "RevealPoint", cf * CFrame.new(0, 5.2, 0), Vector3.new(1, 1, 1)) -- fossil appears here during the reveal
	m.PrimaryPart = top
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
end

------------------------------------------------------------------------------------------
-- SHOVEL SHOP
------------------------------------------------------------------------------------------
do
	local pos = CONFIG.ShovelShop
	local m = model(root, "ShovelShop")
	m:SetAttribute("Interaction", "Shop")
	local cf = lookFlat(pos, Vector3.new(0, 0, pos.Z))
	local deck = block(m, "Deck", Vector3.new(20, 0.6, 14), cf * CFrame.new(0, 0.3, 0), C.Wood, Enum.Material.WoodPlanks)
	block(m, "Counter", Vector3.new(16, 4, 3), cf * CFrame.new(0, 2.6, -4), C.Adobe[2], Enum.Material.SmoothPlastic)
	block(m, "CounterTop", Vector3.new(17, 0.4, 3.6), cf * CFrame.new(0, 4.8, -4), C.DarkWood, Enum.Material.Wood)
	block(m, "BackWall", Vector3.new(20, 12, 1), cf * CFrame.new(0, 6.6, 6.5), C.Adobe[1], Enum.Material.SmoothPlastic)
	block(m, "SideWallLeft", Vector3.new(1, 12, 7), cf * CFrame.new(-9.5, 6.6, 3), C.Adobe[1], Enum.Material.SmoothPlastic)
	block(m, "SideWallRight", Vector3.new(1, 12, 7), cf * CFrame.new(9.5, 6.6, 3), C.Adobe[1], Enum.Material.SmoothPlastic)
	block(m, "Roof", Vector3.new(21, 0.8, 14), cf * CFrame.new(0, 13, 0), C.AdobeTrim, Enum.Material.SmoothPlastic)
	for i = 1, 5 do
		local x = -10 + (i - 0.5) * 4
		block(m, "AwningStripe_" .. i, Vector3.new(4, 0.4, 6), cf * CFrame.new(x, 12, -9.4) * CFrame.Angles(math.rad(-18), 0, 0),
			(i % 2 == 1) and C.Red or C.Cream, Enum.Material.Fabric, { CastShadow = false })
	end
	-- Shovel rack: one shovel per early tier, blade down
	local rack = folder(m, "ShovelRack")
	local shovelColors = {
		{ "Rusty", Color3.fromRGB(150, 110, 80), Enum.Material.CorrodedMetal },
		{ "Iron", Color3.fromRGB(170, 172, 180), Enum.Material.Metal },
		{ "Gold", C.Gold, Enum.Material.Metal },
		{ "Crystal", Color3.fromRGB(170, 140, 255), Enum.Material.Neon },
	}
	for i, s in shovelColors do
		local x = -7.5 + (i - 1) * 5
		cyl(rack, "Handle_" .. s[1], 5, 0.35, cf * CFrame.new(x, 7.8, 5.6), C.Wood, Enum.Material.Wood, { CastShadow = false })
		block(rack, "Grip_" .. s[1], Vector3.new(1.4, 0.35, 0.35), cf * CFrame.new(x, 10.3, 5.6), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
		block(rack, "Blade_" .. s[1], Vector3.new(1.7, 2.1, 0.3), cf * CFrame.new(x, 4.6, 5.6), s[2], s[3], { CastShadow = false })
	end
	local lantern = block(m, "Lantern", Vector3.new(1.2, 1.6, 1.2), cf * CFrame.new(0, 11.4, -2), C.LampGlow, Enum.Material.Neon, { CastShadow = false })
	light(lantern, 18, 1.4)
	local board = block(m, "SignBoard", Vector3.new(14, 3, 0.5), cf * CFrame.new(0, 15.2, -6.6), C.Wood, Enum.Material.Wood)
	sign(board, "SHOVEL SHOP", Enum.NormalId.Front)
	local keeper = marker(m, "ShopkeeperSpot", cf * CFrame.new(0, 3.1, 0.5), Vector3.new(2, 5, 2)) -- Moley stands here in pass 3
	keeper:SetAttribute("Role", "Shopkeeper")
	marker(m, "InteractPoint", cf * CFrame.new(0, 2.5, -7), Vector3.new(4, 4, 2))
	m.PrimaryPart = deck
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
end

------------------------------------------------------------------------------------------
-- MUSEUM PLOTS: 3 west (facing east), 3 east (facing west), 8 pedestals each
------------------------------------------------------------------------------------------
do
	local plots = folder(root, "MuseumPlots")
	local P = CONFIG.Plots
	local half = P.Size / 2 -- 28
	local plotIndex = 0
	local function buildPlot(center, facing)
		plotIndex += 1
		local id = plotIndex
		local color = C.PlotColors[id]
		local m = model(plots, "Plot_" .. id)
		m:SetAttribute("PlotId", id)
		m:SetAttribute("OwnerUserId", 0)
		m:SetAttribute("Theme", "Classic")
		m:SetAttribute("PedestalCount", 8)
		-- local -Z = entrance side (toward the walkway); +Z = back wall
		local cf = CFrame.lookAt(center, center + facing)

		local structure = folder(m, "Structure")
		local foundation = block(structure, "Foundation", Vector3.new(P.Size + 2, 0.8, P.Size + 2), cf * CFrame.new(0, 0.4, 0), C.PlazaRing, Enum.Material.Sandstone)
		block(structure, "Floor", Vector3.new(P.Size - 2, 0.3, P.Size - 2), cf * CFrame.new(0, 0.95, 0), C.Marble, Enum.Material.Marble)
		block(structure, "Carpet", Vector3.new(6, 0.1, P.Size - 8), cf * CFrame.new(0, 1.15, -2), color, Enum.Material.Fabric, { CastShadow = false })
		block(structure, "BackWall", Vector3.new(P.Size, 16, 2), cf * CFrame.new(0, 9.1, half), C.Adobe[1], Enum.Material.SmoothPlastic)
		block(structure, "SideWallLeft", Vector3.new(2, 16, P.Size), cf * CFrame.new(-half, 9.1, 0), C.Adobe[1], Enum.Material.SmoothPlastic)
		block(structure, "SideWallRight", Vector3.new(2, 16, P.Size), cf * CFrame.new(half, 9.1, 0), C.Adobe[1], Enum.Material.SmoothPlastic)
		block(structure, "BackWallCap", Vector3.new(P.Size + 2, 1, 3), cf * CFrame.new(0, 17.6, half), C.AdobeTrim, Enum.Material.SmoothPlastic)
		block(structure, "SideWallCapLeft", Vector3.new(3, 1, P.Size + 2), cf * CFrame.new(-half, 17.6, 0), C.AdobeTrim, Enum.Material.SmoothPlastic)
		block(structure, "SideWallCapRight", Vector3.new(3, 1, P.Size + 2), cf * CFrame.new(half, 17.6, 0), C.AdobeTrim, Enum.Material.SmoothPlastic)
		block(structure, "Banner", Vector3.new(40, 3, 0.2), cf * CFrame.new(0, 13, half - 1.1), color, Enum.Material.Fabric, { CastShadow = false })
		for i, x in { -26, -12, 12, 26 } do
			cyl(structure, "Column_" .. i, 16, 2.4, cf * CFrame.new(x, 9.1, -half + 1), C.Marble, Enum.Material.Marble)
		end
		block(structure, "Lintel", Vector3.new(P.Size + 2, 3, 3), cf * CFrame.new(0, 18.6, -half + 1), C.AdobeTrim, Enum.Material.SmoothPlastic)
		-- Pediment: two wedges turned sideways make a triangle over the entrance
		wedge(structure, "PedimentLeft", Vector3.new(3, 6, half + 1), cf * CFrame.new(-(half + 1) / 2, 23.1, -half + 1) * CFrame.Angles(0, math.rad(90), 0), C.Adobe[3], Enum.Material.SmoothPlastic)
		wedge(structure, "PedimentRight", Vector3.new(3, 6, half + 1), cf * CFrame.new((half + 1) / 2, 23.1, -half + 1) * CFrame.Angles(0, math.rad(-90), 0), C.Adobe[3], Enum.Material.SmoothPlastic)
		local signBoard = block(structure, "OwnerSign", Vector3.new(28, 3.6, 0.4), cf * CFrame.new(0, 18.6, -half - 0.7), color, Enum.Material.SmoothPlastic)
		local gui = sign(signBoard, "MUSEUM PLOT " .. id, Enum.NormalId.Front)
		gui.Label.Name = "OwnerLabel"
		-- Ticket booth inside the front-right corner
		local booth = model(structure, "TicketBooth")
		local boothBody = block(booth, "Body", Vector3.new(5, 5, 4), cf * CFrame.new(20, 3.6, -21), C.Adobe[2], Enum.Material.SmoothPlastic)
		block(booth, "Roof", Vector3.new(6, 0.6, 5), cf * CFrame.new(20, 6.4, -21), color, Enum.Material.SmoothPlastic)
		block(booth, "Window", Vector3.new(3, 1.6, 0.2), cf * CFrame.new(20, 4.4, -23.05), C.WindowGlow, Enum.Material.Neon, { CastShadow = false })
		booth.PrimaryPart = boothBody
		-- Potted plants in the back corners
		for i, x in { -23, 23 } do
			cyl(structure, "Pot_" .. i, 2, 2.6, cf * CFrame.new(x, 2.1, half - 4), C.AdobeTrim, Enum.Material.SmoothPlastic, { CastShadow = false })
			ball(structure, "Plant_" .. i, 3.6, cf * CFrame.new(x, 4.4, half - 4), C.Cactus, Enum.Material.SmoothPlastic, { CastShadow = false })
		end

		-- 8 pedestals: 2 rows x 4
		local pedestals = folder(m, "Pedestals")
		local n = 0
		for _, z in { 2, 16 } do
			for _, x in { -18, -6, 6, 18 } do
				n += 1
				local ped = model(pedestals, "Pedestal_" .. n)
				ped:SetAttribute("PedestalIndex", n)
				ped:SetAttribute("Occupied", false)
				local plinth = block(ped, "Plinth", Vector3.new(6, 0.6, 6), cf * CFrame.new(x, 1.4, z), C.PlazaRing, Enum.Material.Sandstone)
				block(ped, "Column", Vector3.new(4.4, 3, 4.4), cf * CFrame.new(x, 3.2, z), C.Marble, Enum.Material.Marble)
				local cap = block(ped, "Cap", Vector3.new(5.6, 0.6, 5.6), cf * CFrame.new(x, 5, z), C.Gold, Enum.Material.SmoothPlastic)
				new("Attachment", cap, { Name = "DisplayPoint", Position = Vector3.new(0, 0.3, 0) }) -- fossil sits here
				new("Attachment", plinth, { Name = "ViewPoint", Position = Vector3.new(0, 0, -6) }) -- visitors stand here
				ped.PrimaryPart = cap
			end
		end

		-- Claim pad on the walkway and the visitor entry point
		local pad = block(m, "ClaimPad", Vector3.new(10, 0.3, 6), cf * CFrame.new(0, 0.15, -half - 5), color, Enum.Material.Neon, { Transparency = 0.25, CastShadow = false })
		pad:SetAttribute("Role", "ClaimPad")
		marker(m, "VisitorEntry", cf * CFrame.new(0, 3, -half - 11))
		m.PrimaryPart = foundation
		m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	end

	for _, z in P.Zs do
		buildPlot(Vector3.new(P.WestX, 0, z), Vector3.new(1, 0, 0))
	end
	for _, z in P.Zs do
		buildPlot(Vector3.new(P.EastX, 0, z), Vector3.new(-1, 0, 0))
	end
end

------------------------------------------------------------------------------------------
-- TOWN: adobe houses, water tower, canyon gate
------------------------------------------------------------------------------------------
do
	local town = folder(root, "Town")
	local houses = folder(town, "Houses")
	for i, pos in CONFIG.HouseSpots do
		local m = model(houses, "House_" .. i)
		local w, d, h = rand(14, 20), rand(12, 16), rand(9, 12)
		local cf = lookFlat(pos, Vector3.new(0, 0, pos.Z)) * CFrame.Angles(0, math.rad(rand(-8, 8)), 0)
		local color = C.Adobe[(i - 1) % #C.Adobe + 1]
		local body = block(m, "Body", Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), color, Enum.Material.SmoothPlastic)
		block(m, "Parapet", Vector3.new(w + 0.8, 1, d + 0.8), cf * CFrame.new(0, h + 0.5, 0), C.AdobeTrim, Enum.Material.SmoothPlastic)
		local topY = h + 1
		if i % 3 ~= 0 then -- most houses get a second storey
			local w2, d2, h2 = w * 0.55, d * 0.6, rand(6, 8)
			block(m, "UpperBody", Vector3.new(w2, h2, d2), cf * CFrame.new(w * 0.15, h + h2 / 2, d * 0.12), color, Enum.Material.SmoothPlastic)
			block(m, "UpperParapet", Vector3.new(w2 + 0.6, 0.8, d2 + 0.6), cf * CFrame.new(w * 0.15, h + h2 + 0.4, d * 0.12), C.AdobeTrim, Enum.Material.SmoothPlastic)
			block(m, "UpperWindow", Vector3.new(2, 2, 0.2), cf * CFrame.new(w * 0.15, h + h2 * 0.55, d * 0.12 - d2 / 2 - 0.05), C.WindowGlow, Enum.Material.Neon, { CastShadow = false })
			topY = h + h2 + 0.8
		end
		block(m, "Door", Vector3.new(3, 5.5, 0.3), cf * CFrame.new(-w * 0.2, 2.75, -d / 2 - 0.1), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
		block(m, "WindowLeft", Vector3.new(2.2, 2.2, 0.2), cf * CFrame.new(-w * 0.2 - 4, h * 0.55, -d / 2 - 0.05), C.WindowGlow, Enum.Material.Neon, { CastShadow = false })
		block(m, "WindowRight", Vector3.new(2.2, 2.2, 0.2), cf * CFrame.new(w * 0.25, h * 0.55, -d / 2 - 0.05), C.WindowGlow, Enum.Material.Neon, { CastShadow = false })
		for v = 1, 4 do -- wooden roof beams (vigas) poking out of the front
			local x = -w / 2 + v * (w / 5)
			hcyl(m, "Viga_" .. v, 2, 0.6, cf * CFrame.new(x, h - 0.9, -d / 2 - 0.6) * CFrame.Angles(0, math.rad(90), 0), C.DarkWood, Enum.Material.Wood, { CastShadow = false })
		end
		block(m, "Awning", Vector3.new(6, 0.3, 3), cf * CFrame.new(-w * 0.2, 6.4, -d / 2 - 1.4) * CFrame.Angles(math.rad(-12), 0, 0),
			C.PlotColors[(i - 1) % #C.PlotColors + 1], Enum.Material.Fabric, { CastShadow = false })
		m:SetAttribute("Height", topY)
		m.PrimaryPart = body
	end

	-- Water tower
	local tower = model(town, "WaterTower")
	local tPos = CONFIG.WaterTower
	for i, off in { Vector3.new(-3, 0, -3), Vector3.new(3, 0, -3), Vector3.new(-3, 0, 3), Vector3.new(3, 0, 3) } do
		block(tower, "Leg_" .. i, Vector3.new(0.8, 16, 0.8), CFrame.new(tPos + off + Vector3.new(0, 8, 0)), C.DarkWood, Enum.Material.Wood)
	end
	local tank = cyl(tower, "Tank", 8, 9, CFrame.new(tPos + Vector3.new(0, 20, 0)), C.Wood, Enum.Material.WoodPlanks)
	cyl(tower, "TankBandLow", 0.5, 9.3, CFrame.new(tPos + Vector3.new(0, 17.5, 0)), C.Iron, Enum.Material.Metal, { CastShadow = false })
	cyl(tower, "TankBandHigh", 0.5, 9.3, CFrame.new(tPos + Vector3.new(0, 22.5, 0)), C.Iron, Enum.Material.Metal, { CastShadow = false })
	cyl(tower, "Lid", 1, 10, CFrame.new(tPos + Vector3.new(0, 24.5, 0)), C.AdobeTrim, Enum.Material.SmoothPlastic)
	cyl(tower, "LidTop", 1, 5, CFrame.new(tPos + Vector3.new(0, 25.5, 0)), C.AdobeTrim, Enum.Material.SmoothPlastic)
	tower.PrimaryPart = tank

	-- Canyon gate where visitors arrive
	local gate = model(town, "CanyonGate")
	local gz = CONFIG.GateZ
	block(gate, "PillarLeft", Vector3.new(4, 18, 4), CFrame.new(-12, 9, gz), C.Adobe[4], Enum.Material.SmoothPlastic)
	block(gate, "PillarRight", Vector3.new(4, 18, 4), CFrame.new(12, 9, gz), C.Adobe[4], Enum.Material.SmoothPlastic)
	block(gate, "PillarCapLeft", Vector3.new(5, 1, 5), CFrame.new(-12, 18.5, gz), C.AdobeTrim, Enum.Material.SmoothPlastic)
	block(gate, "PillarCapRight", Vector3.new(5, 1, 5), CFrame.new(12, 18.5, gz), C.AdobeTrim, Enum.Material.SmoothPlastic)
	local gateBeam = block(gate, "SignBeam", Vector3.new(30, 4, 1.2), CFrame.new(0, 16, gz), C.Wood, Enum.Material.Wood)
	sign(gateBeam, "MOLEY MUSEUM", Enum.NormalId.Back) -- readable by arriving visitors
	sign(gateBeam, "COME BACK SOON!", Enum.NormalId.Front)
	for i, x in { -12, 12 } do
		local lantern = block(gate, "Lantern_" .. i, Vector3.new(1.4, 1.8, 1.4), CFrame.new(x, 14, gz + 2.6), C.LampGlow, Enum.Material.Neon, { CastShadow = false })
		light(lantern, 18, 1.4)
	end
	gate.PrimaryPart = gateBeam
end

------------------------------------------------------------------------------------------
-- MARKERS used by later passes
------------------------------------------------------------------------------------------
do
	local markers = folder(root, "Markers")
	marker(markers, "VisitorSpawn", CFrame.new(0, 3, CONFIG.GateZ + 14))
	marker(markers, "PlazaCenter", CFrame.new(CONFIG.Plaza.Center + Vector3.new(0, 3, 0)))
end

------------------------------------------------------------------------------------------
-- FINISH
------------------------------------------------------------------------------------------
local partCount, lightCount = 0, 0
for _, d in root:GetDescendants() do
	if d:IsA("BasePart") then
		partCount += 1
	elseif d:IsA("PointLight") then
		lightCount += 1
	end
end

if recordingId then
	ChangeHistoryService:FinishRecording(recordingId, Enum.FinishRecordingOperation.Commit)
end
pcall(function()
	game:GetService("Selection"):Set({ root })
end)
print(string.format("[MoleyMuseum] World built: %d parts, %d lights. Press Play to test.", partCount, lightCount))
