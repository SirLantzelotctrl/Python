--!strict
-- Builds fossil display models. One base bone mesh made of parts; the six rarity tiers are made
-- from it with materials, accessories and (for the top tiers) ParticleEmitters.
-- Pass 3 swaps the base for an imported mesh if FossilModels.BaseMesh is set.

local Config = require(script.Parent.Config)

local FossilModels = {}

-- Optional: set to a MeshPart template (ReplicatedStorage.MoleyAssets.FossilBase) in pass 3.
FossilModels.BaseMesh = nil :: MeshPart?

local TIERS = {
	Dusty = { Material = Enum.Material.Sandstone, Tint = Color3.fromRGB(196, 176, 150), Reflectance = 0 },
	Polished = { Material = Enum.Material.SmoothPlastic, Tint = Color3.fromRGB(240, 232, 210), Reflectance = 0.08 },
	Rare = { Material = Enum.Material.Marble, Tint = Color3.fromRGB(170, 210, 255), Reflectance = 0.05 },
	Ancient = { Material = Enum.Material.Glass, Tint = Color3.fromRGB(196, 150, 255), Reflectance = 0.15 },
	Mythic = { Material = Enum.Material.Metal, Tint = Color3.fromRGB(255, 200, 90), Reflectance = 0.2 },
	Lost = { Material = Enum.Material.Neon, Tint = Color3.fromRGB(255, 110, 160), Reflectance = 0 },
}

local function part(parent: Instance, name: string, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, reflectance: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Reflectance = reflectance
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Builds the model centered at the origin, standing on y = 0. scale 1 = fits a 5-stud pedestal cap.
function FossilModels.Build(setName: string, pieceName: string, rarityName: string, scale: number?): Model
	local s = scale or 1
	local tier = TIERS[rarityName] or TIERS.Dusty
	local rarity = Config.Rarities[Config.RarityIndex[rarityName] or 1]
	local m = Instance.new("Model")
	m.Name = string.format("%s %s (%s)", setName, pieceName, rarityName)
	m:SetAttribute("Set", setName)
	m:SetAttribute("Piece", pieceName)
	m:SetAttribute("Rarity", rarityName)

	-- Base: a little rock slab the bone rests on
	local slab = part(m, "Slab", Enum.PartType.Block, Vector3.new(3.6, 0.5, 2.2) * s, CFrame.new(0, 0.25 * s, 0), Color3.fromRGB(150, 110, 80), Enum.Material.Slate, 0)

	-- The bone: shaft + four knobs, tilted a little
	local boneCF = CFrame.new(0, 1.35 * s, 0) * CFrame.Angles(0, math.rad(20), math.rad(12))
	local core: BasePart
	if FossilModels.BaseMesh then
		local mesh = (FossilModels.BaseMesh :: MeshPart):Clone()
		mesh.Name = "Core"
		mesh.Size = mesh.Size * s
		mesh.CFrame = boneCF
		mesh.Color = tier.Tint
		mesh.Material = tier.Material
		mesh.Reflectance = tier.Reflectance
		mesh.Anchored = true
		mesh.CanCollide = false
		mesh.CanQuery = false
		mesh.CanTouch = false
		mesh.CastShadow = false
		mesh.Parent = m
		core = mesh
	else
		core = part(m, "Core", Enum.PartType.Cylinder, Vector3.new(2.6, 0.7, 0.7) * s, boneCF, tier.Tint, tier.Material, tier.Reflectance)
		for i, off in { Vector3.new(-1.3, 0.3, 0), Vector3.new(-1.3, -0.3, 0), Vector3.new(1.3, 0.3, 0), Vector3.new(1.3, -0.3, 0) } do
			part(m, "Knob_" .. i, Enum.PartType.Ball, Vector3.new(0.9, 0.9, 0.9) * s, boneCF * CFrame.new(off * s), tier.Tint, tier.Material, tier.Reflectance)
		end
	end

	-- Rarity accessories
	local idx = Config.RarityIndex[rarityName] or 1
	if idx >= 3 then -- Rare+: colored trim ring on the slab
		part(m, "Trim", Enum.PartType.Block, Vector3.new(3.8, 0.15, 2.4) * s, CFrame.new(0, 0.55 * s, 0), rarity.Color, Enum.Material.Neon, 0)
	end
	if idx >= 4 then -- Ancient+: floating rune ring
		local ring = part(m, "RuneRing", Enum.PartType.Cylinder, Vector3.new(0.12, 3.2, 3.2) * s, CFrame.new(0, 1.35 * s, 0) * CFrame.Angles(0, 0, math.rad(90)), rarity.Color, Enum.Material.Neon, 0)
		ring.Transparency = 0.55
	end
	if idx >= 5 then -- Mythic+: sparkles
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Name = "Sparkle"
		sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkle.Color = ColorSequence.new(rarity.Color)
		sparkle.LightEmission = 1
		sparkle.Size = NumberSequence.new(0.35 * s, 0)
		sparkle.Lifetime = NumberRange.new(0.8, 1.4)
		sparkle.Rate = if idx >= 6 then 14 else 6
		sparkle.Speed = NumberRange.new(0.5, 1.5)
		sparkle.SpreadAngle = Vector2.new(180, 180)
		sparkle.Parent = core
	end
	if idx >= 6 then -- Lost: halo + light
		part(m, "Halo", Enum.PartType.Cylinder, Vector3.new(0.1, 1.6, 1.6) * s, CFrame.new(0, 2.7 * s, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(255, 240, 200), Enum.Material.Neon, 0)
		local glow = Instance.new("PointLight")
		glow.Color = rarity.Color
		glow.Range = 12
		glow.Brightness = 1.5
		glow.Shadows = false
		glow.Parent = core
	end

	m.PrimaryPart = slab
	return m
end

return FossilModels
