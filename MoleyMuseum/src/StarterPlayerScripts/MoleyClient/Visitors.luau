-- Cosmetic museum visitors, simulated on each client (no server cost, no replication).
-- They walk in, admire occupied pedestals, cheer, and leave. Far plots are skipped.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Visitors = {}

local MAX_PER_PLOT = 8
local SIM_DISTANCE = 260
local SPEED = 7

local rng = Random.new()
local plots: { Model } = {}
local crowds: { [Model]: { any } } = {}

local SHIRTS = {
	Color3.fromRGB(230, 90, 80), Color3.fromRGB(80, 150, 230), Color3.fromRGB(240, 200, 70),
	Color3.fromRGB(110, 190, 110), Color3.fromRGB(190, 110, 220), Color3.fromRGB(250, 150, 60),
}
local SKINS = { Color3.fromRGB(255, 220, 190), Color3.fromRGB(224, 172, 130), Color3.fromRGB(160, 110, 80), Color3.fromRGB(110, 76, 56) }

local function part(parent: Instance, shape: Enum.PartType, size: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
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

local function makeVisitor(): any
	local m = Instance.new("Model")
	m.Name = "Visitor"
	local shirt = SHIRTS[rng:NextInteger(1, #SHIRTS)]
	local skin = SKINS[rng:NextInteger(1, #SKINS)]
	local legs = part(m, Enum.PartType.Block, Vector3.new(1.4, 1.6, 0.9), Color3.fromRGB(60, 60, 80))
	local body = part(m, Enum.PartType.Block, Vector3.new(1.8, 1.8, 1), shirt)
	local head = part(m, Enum.PartType.Ball, Vector3.new(1.5, 1.5, 1.5), skin)
	local hat = if rng:NextNumber() < 0.4 then part(m, Enum.PartType.Cylinder, Vector3.new(0.5, 1.8, 1.8), shirt:Lerp(Color3.new(1, 1, 1), 0.3)) else nil
	return { Model = m, Legs = legs, Body = body, Head = head, Hat = hat, Pos = Vector3.zero, Target = nil, Wait = 0, Visits = 0, Phase = rng:NextNumber() * 6, Leaving = false, Yaw = 0 }
end

local function place(v: any, t: number)
	local bob = if v.Moving then math.abs(math.sin(t * 9 + v.Phase)) * 0.25 else math.sin(t * 2 + v.Phase) * 0.05
	local base = CFrame.new(v.Pos) * CFrame.Angles(0, v.Yaw, 0)
	v.Legs.CFrame = base * CFrame.new(0, 0.8 + bob * 0.3, 0)
	v.Body.CFrame = base * CFrame.new(0, 2.5 + bob, 0)
	local cheer = if v.Cheer and v.Cheer > t then math.abs(math.sin(t * 14)) * 0.6 else 0
	v.Head.CFrame = base * CFrame.new(0, 4.15 + bob + cheer, 0)
	if v.Hat then
		v.Hat.CFrame = base * CFrame.new(0, 4.95 + bob + cheer, 0) * CFrame.Angles(0, 0, math.rad(90))
	end
end

local function occupiedViewPoints(plot: Model): { { View: Vector3, Look: Vector3 } }
	local list = {}
	local pedestals = plot:FindFirstChild("Pedestals")
	if not pedestals then
		return list
	end
	for _, ped in pedestals:GetChildren() do
		if ped:GetAttribute("Occupied") then
			local plinth = ped:FindFirstChild("Plinth")
			local view = plinth and plinth:FindFirstChild("ViewPoint") :: Attachment?
			if view and plinth then
				local p = view.WorldPosition
				table.insert(list, { View = Vector3.new(p.X, plot:GetPivot().Position.Y + 0.7, p.Z), Look = (plinth :: BasePart).Position })
			end
		end
	end
	return list
end

local function entryOf(plot: Model): Vector3
	local e = plot:FindFirstChild("VisitorEntry", true) :: BasePart?
	if e then
		return Vector3.new(e.Position.X, plot:GetPivot().Position.Y - 0.4, e.Position.Z)
	end
	return plot:GetPivot().Position
end

local function pickTarget(v: any, plot: Model)
	local views = occupiedViewPoints(plot)
	if v.Visits >= 3 or #views == 0 then
		v.Leaving = true
		v.Target = entryOf(plot)
		v.LookAt = nil
		return
	end
	local choice = views[rng:NextInteger(1, #views)]
	v.Target = choice.View + Vector3.new(rng:NextNumber(-1.5, 1.5), 0, rng:NextNumber(-1, 1))
	v.LookAt = choice.Look
	v.Visits += 1
end

function Visitors.Init()
	local folder = Workspace:WaitForChild("MoleyMuseum"):WaitForChild("MuseumPlots")
	for _, p in folder:GetChildren() do
		if p:IsA("Model") then
			table.insert(plots, p)
			crowds[p] = {}
		end
	end
	local holder = Instance.new("Folder")
	holder.Name = "ClientVisitors"
	holder.Parent = Workspace
	Visitors.Holder = holder
end

function Visitors.Step(dt: number)
	local camera = Workspace.CurrentCamera
	local camPos = if camera then camera.CFrame.Position else Vector3.zero
	local t = os.clock()
	for _, plot in plots do
		local crowd = crowds[plot]
		local wanted = math.min(MAX_PER_PLOT, (plot:GetAttribute("Visitors") or 0) :: number)
		local near = (plot:GetPivot().Position - camPos).Magnitude < SIM_DISTANCE
		if not near then
			wanted = 0
		end
		-- spawn
		local active = 0
		for _, v in crowd do
			if not v.Leaving then
				active += 1
			end
		end
		if active < wanted and rng:NextNumber() < dt * 1.5 then
			local v = makeVisitor()
			v.Pos = entryOf(plot) + Vector3.new(rng:NextNumber(-3, 3), 0, 0)
			v.Model.Parent = Visitors.Holder
			pickTarget(v, plot)
			table.insert(crowd, v)
		elseif active > wanted then
			for _, v in crowd do
				if not v.Leaving then
					v.Leaving = true
					v.Target = entryOf(plot)
					break
				end
			end
		end
		-- move
		for i = #crowd, 1, -1 do
			local v = crowd[i]
			if not near then
				v.Model:Destroy()
				table.remove(crowd, i)
				continue
			end
			v.Moving = false
			if v.Wait > 0 then
				v.Wait -= dt
				if v.Wait <= 0 then
					pickTarget(v, plot)
				end
			elseif v.Target then
				local d = v.Target - v.Pos
				local flat = Vector3.new(d.X, 0, d.Z)
				if flat.Magnitude < 0.4 then
					if v.Leaving then
						v.Model:Destroy()
						table.remove(crowd, i)
						continue
					end
					v.Wait = rng:NextNumber(3, 6)
					v.Cheer = t + 1.2
					if v.LookAt then
						local l = v.LookAt - v.Pos
						v.Yaw = math.atan2(-l.X, -l.Z)
					end
				else
					v.Moving = true
					local step = math.min(flat.Magnitude, SPEED * dt)
					v.Pos += flat.Unit * step
					v.Pos = Vector3.new(v.Pos.X, v.Pos.Y + (v.Target.Y - v.Pos.Y) * math.min(1, dt * 4), v.Pos.Z)
					v.Yaw = math.atan2(-flat.X, -flat.Z)
				end
			end
			place(v, t)
		end
	end
end

local _ = Players
return Visitors
