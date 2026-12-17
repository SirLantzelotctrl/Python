-- Moley built from parts, on-model with the chosen concept: round warm-brown body, cream belly
-- and muzzle, big pink paws and nose, dented yellow miner helmet with a glowing headlamp.
-- Used as the shopkeeper and the companion. If ReplicatedStorage.MoleyAssets.Moley (an imported
-- mesh model) exists, that is cloned instead.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoleyRig = {}

local FUR = Color3.fromRGB(122, 84, 62)
local BELLY = Color3.fromRGB(236, 206, 170)
local PINK = Color3.fromRGB(246, 150, 170)
local HELMET = Color3.fromRGB(250, 196, 46)
local LAMP = Color3.fromRGB(255, 244, 196)
local EYE = Color3.fromRGB(30, 24, 26)

local function p(parent: Instance, name: string, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Build Moley with his feet at `cf` (looking along cf.LookVector). scale 1 = 5 studs tall.
function MoleyRig.Build(scale: number?, skin: string?): Model
	local s = scale or 1
	local assets = ReplicatedStorage:FindFirstChild("MoleyAssets")
	local imported = assets and assets:FindFirstChild("Moley")
	if imported and imported:IsA("Model") then
		local m = imported:Clone()
		m:ScaleTo(s)
		m.Name = "Moley"
		return m
	end

	local m = Instance.new("Model")
	m.Name = "Moley"
	local o = CFrame.new()
	local function at(x: number, y: number, z: number): CFrame
		return o * CFrame.new(x * s, y * s, z * s)
	end
	local ball = Enum.PartType.Ball
	local body = p(m, "Body", ball, Vector3.new(3.6, 3.6, 3.6) * s, at(0, 2.1, 0), FUR)
	body.Anchored = true
	p(m, "Belly", ball, Vector3.new(2.6, 2.6, 2.6) * s, at(0, 1.9, -0.65), BELLY)
	p(m, "Muzzle", ball, Vector3.new(1.5, 1.1, 1.2) * s, at(0, 2.45, -1.55), BELLY)
	local nose = p(m, "Nose", ball, Vector3.new(0.62, 0.5, 0.5) * s, at(0, 2.7, -2.15), PINK)
	nose.Material = Enum.Material.SmoothPlastic
	p(m, "EyeLeft", ball, Vector3.new(0.34, 0.42, 0.2) * s, at(-0.48, 3.1, -1.55), EYE)
	p(m, "EyeRight", ball, Vector3.new(0.34, 0.42, 0.2) * s, at(0.48, 3.1, -1.55), EYE)
	p(m, "ShineLeft", ball, Vector3.new(0.12, 0.12, 0.08) * s, at(-0.42, 3.2, -1.66), Color3.new(1, 1, 1), Enum.Material.Neon)
	p(m, "ShineRight", ball, Vector3.new(0.12, 0.12, 0.08) * s, at(0.54, 3.2, -1.66), Color3.new(1, 1, 1), Enum.Material.Neon)
	p(m, "CheekLeft", ball, Vector3.new(0.4, 0.25, 0.1) * s, at(-0.95, 2.55, -1.45), Color3.fromRGB(240, 150, 150))
	p(m, "CheekRight", ball, Vector3.new(0.4, 0.25, 0.1) * s, at(0.95, 2.55, -1.45), Color3.fromRGB(240, 150, 150))
	-- Huge pink paws with claws
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "Left" else "Right"
		local paw = at(side * 1.75, 1.75, -0.95) * CFrame.Angles(0, 0, math.rad(side * -25))
		p(m, "Paw" .. tag, ball, Vector3.new(1.5, 1.2, 1.25) * s, paw, PINK)
		for c = -1, 1 do
			p(m, "Claw" .. tag .. c, ball, Vector3.new(0.25, 0.25, 0.42) * s, paw * CFrame.new(c * 0.42 * s, -0.35 * s, -0.55 * s), Color3.fromRGB(250, 236, 220))
		end
		p(m, "Foot" .. tag, ball, Vector3.new(1.2, 0.6, 1.4) * s, at(side * 0.85, 0.3, -0.35), PINK)
	end
	-- Dented yellow miner helmet with headlamp
	p(m, "Helmet", ball, Vector3.new(2.9, 1.8, 2.9) * s, at(0, 3.75, 0.05), HELMET)
	p(m, "HelmetBrim", Enum.PartType.Cylinder, Vector3.new(0.2, 3.3, 3.3) * s, at(0, 3.15, -0.15) * CFrame.Angles(0, 0, math.rad(90)), HELMET)
	p(m, "HelmetDent", ball, Vector3.new(0.7, 0.35, 0.7) * s, at(0.75, 4.35, -0.2), Color3.fromRGB(220, 166, 30))
	p(m, "LampMount", Enum.PartType.Block, Vector3.new(0.7, 0.6, 0.3) * s, at(0, 3.75, -1.38), Color3.fromRGB(70, 70, 76), Enum.Material.Metal)
	local lamp = p(m, "Headlamp", Enum.PartType.Cylinder, Vector3.new(0.25, 0.62, 0.62) * s, at(0, 3.75, -1.55) * CFrame.Angles(0, math.rad(90), 0), LAMP, Enum.Material.Neon)
	local beam = Instance.new("SpotLight")
	beam.Name = "Beam"
	beam.Face = Enum.NormalId.Right -- local +X points forward after the 90 degree turn
	beam.Angle = 50
	beam.Range = 18
	beam.Brightness = 2
	beam.Color = LAMP
	beam.Shadows = false
	beam.Parent = lamp
	-- Little tail
	p(m, "Tail", ball, Vector3.new(0.5, 0.5, 0.7) * s, at(0, 0.9, 1.85), PINK)

	-- weld everything to the body so the model moves as one
	for _, part in m:GetChildren() do
		if part:IsA("BasePart") and part ~= body then
			local w = Instance.new("WeldConstraint")
			w.Part0 = body
			w.Part1 = part
			w.Parent = part
		end
	end
	m.PrimaryPart = body
	m:SetAttribute("FeetOffset", 2.1 * s)
	if skin then
		MoleyRig.ApplySkin(m, skin)
	end
	return m
end

-- Daily Shop skins recolor the helmet (and fur for Golden/Frozen/Candy).
MoleyRig.Skins = {
	Classic = {},
	Astronaut = { Helmet = Color3.fromRGB(240, 244, 250), Material = Enum.Material.SmoothPlastic },
	Pirate = { Helmet = Color3.fromRGB(40, 34, 40) },
	Frozen = { Helmet = Color3.fromRGB(170, 220, 255), Fur = Color3.fromRGB(200, 226, 245), Material = Enum.Material.Ice },
	Candy = { Helmet = Color3.fromRGB(255, 140, 200), Fur = Color3.fromRGB(250, 190, 220) },
	Golden = { Helmet = Color3.fromRGB(255, 210, 80), Fur = Color3.fromRGB(230, 180, 60), Material = Enum.Material.Metal },
}

function MoleyRig.ApplySkin(m: Model, skin: string)
	local def = MoleyRig.Skins[skin]
	if not def then
		return
	end
	for _, part in m:GetDescendants() do
		if part:IsA("BasePart") then
			if def.Helmet and (part.Name == "Helmet" or part.Name == "HelmetBrim") then
				part.Color = def.Helmet
				part.Material = def.Material or part.Material
			elseif def.Fur and part.Name == "Body" then
				part.Color = def.Fur
			end
		end
	end
end

return MoleyRig
