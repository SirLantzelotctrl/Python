-- Sounds, particles, floating text, camera shake and celebrations. Everything here is local and
-- cheap: short-lived parts, capped particle counts, no shadows.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))
local Sounds = require(Shared:WaitForChild("Sounds"))
local Util = require(Shared:WaitForChild("Util"))

local player = Players.LocalPlayer

local Effects = {}

local soundCache: { [string]: Sound } = {}
local shakeUntil = 0
local shakePower = 0
local folder: Folder

function Effects.Init()
	folder = Instance.new("Folder")
	folder.Name = "ClientEffects"
	folder.Parent = Workspace
	for name, def in Sounds do
		if def.Id ~= "" then
			local s = Instance.new("Sound")
			s.Name = name
			s.SoundId = def.Id
			s.Volume = def.Volume
			s.PlaybackSpeed = def.Pitch
			s.Parent = SoundService
			soundCache[name] = s
		end
	end
	local loop = soundCache.BackgroundLoop
	if loop then
		loop.Looped = true
		loop:Play()
	end
	RunService:BindToRenderStep("MoleyShake", Enum.RenderPriority.Camera.Value + 1, function()
		local camera = Workspace.CurrentCamera
		if camera and os.clock() < shakeUntil then
			local p = shakePower * ((shakeUntil - os.clock()) / 0.6)
			camera.CFrame *= CFrame.Angles(math.rad((math.random() - 0.5) * p), math.rad((math.random() - 0.5) * p), 0)
		end
	end)
end

function Effects.Play(name: string, pitch: number?)
	local s = soundCache[name]
	if not s then
		return
	end
	if pitch then
		local c = s:Clone()
		c.PlaybackSpeed = pitch
		c.Parent = SoundService
		c:Play()
		Debris:AddItem(c, 4)
	else
		SoundService:PlayLocalSound(s)
	end
end

function Effects.Shake(power: number, seconds: number)
	shakePower = math.max(power, if os.clock() < shakeUntil then shakePower else 0)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
end

local function anchorPart(position: Vector3): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Position = position
	p.Parent = folder
	return p
end

function Effects.Burst(position: Vector3, color: Color3, count: number, opts: { [string]: any }?)
	local o = opts or {}
	local holder = anchorPart(position)
	local e = Instance.new("ParticleEmitter")
	e.Texture = o.Texture or "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = o.Light or 0
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, o.Size or 0.9), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.4, o.Life or 0.9)
	e.Speed = NumberRange.new(o.Speed or 8, (o.Speed or 8) * 1.8)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, o.Gravity or -30, 0)
	e.Rate = 0
	e.Parent = holder
	e:Emit(count)
	Debris:AddItem(holder, 2)
end

function Effects.FloatText(position: Vector3, text: string, color: Color3, size: number?)
	local holder = anchorPart(position)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(260, size or 46)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	gui.Parent = holder
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.2
	l.Parent = gui
	TweenService:Create(holder, TweenInfo.new(1.4, Enum.EasingStyle.Quad), { Position = position + Vector3.new(0, 5, 0) }):Play()
	TweenService:Create(l, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(holder, 1.5)
end

local function myHead(): Vector3?
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	return head and head.Position
end

------------------------------------------------------------------------------------------
-- Server events
------------------------------------------------------------------------------------------
function Effects.OnEffect(kind: string, info: any)
	info = info or {}
	if kind == "Hit" then
		local block = info.Block
		if typeof(block) == "Instance" and block:IsA("BasePart") then
			Effects.Play("DigHit", 1.2 + math.random() * 0.3)
			Effects.Burst(block.Position + Vector3.new(0, block.Size.Y / 2, 0), block.Color, if info.Broke then 18 else 6, { Speed = if info.Broke then 12 else 6 })
			if info.Broke then
				Effects.Shake(0.6, 0.15)
			elseif info.MaxHP and info.MaxHP > 1 then
				Effects.FloatText(block.Position + Vector3.new(0, block.Size.Y / 2 + 1, 0), string.rep("|", math.max(1, math.ceil(info.HP / info.MaxHP * 6))), Color3.fromRGB(255, 240, 200), 30)
			end
		end
	elseif kind == "FossilFound" then
		local pos = info.Position or myHead() or Vector3.zero
		Effects.Play("FossilFound")
		Effects.Burst(pos, Color3.fromRGB(255, 230, 150), if info.Special then 40 else 16, { Texture = "rbxasset://textures/particles/sparkles_main.dds", Light = 1, Size = 0.7, Gravity = 4 })
		Effects.FloatText(pos + Vector3.new(0, 3, 0), (if info.Special then "GLOWING " else "") .. "FOSSIL! " .. info.Set, Color3.fromRGB(255, 220, 120), 52)
	elseif kind == "BackpackFull" then
		local head = myHead()
		if head then
			Effects.FloatText(head + Vector3.new(0, 3, 0), "BACKPACK FULL!", Color3.fromRGB(255, 110, 110), 48)
		end
	elseif kind == "Tickets" then
		Effects.Play("TicketGain")
		local head = myHead()
		if head then
			Effects.FloatText(head + Vector3.new(0, 3, 0), "+" .. Util.FormatNumber(info.Amount or 0) .. " Tickets", Color3.fromRGB(255, 210, 80), 44)
		end
	elseif kind == "SetComplete" or kind == "Prestige" or kind == "Upgrade" then
		Effects.Play("RarityReveal", if kind == "Upgrade" then 1.4 else 0.8)
		local head = myHead()
		if head then
			Effects.Burst(head + Vector3.new(0, 4, 0), Color3.fromHSV(math.random(), 0.6, 1), 50, { Texture = "rbxasset://textures/particles/sparkles_main.dds", Light = 1, Speed = 14, Gravity = -12 })
			local text = if kind == "SetComplete" then (info.Set or "") .. " SKELETON COMPLETE!"
				elseif kind == "Prestige" then "GRAND REOPENING! " .. (info.Theme or "")
				else "UPGRADE!"
			Effects.FloatText(head + Vector3.new(0, 4, 0), text, Color3.fromRGB(255, 230, 120), 60)
		end
	elseif kind == "Buried" then
		Effects.Shake(3, 0.8)
		local head = myHead()
		if head then
			Effects.Burst(head, Color3.fromRGB(124, 84, 54), 40, { Speed = 16 })
		end
	end
end

function Effects.OnReveal(f: any)
	local idx = Config.RarityIndex[f.Rarity] or 1
	Effects.Play("RarityReveal", 0.8 + idx * 0.12)
	if idx >= 4 then
		Effects.Shake(0.4 + (idx - 3) * 0.3, 0.3)
	end
	local tableModel = Workspace.MoleyMuseum:FindFirstChild("CleaningTable")
	local point = tableModel and tableModel:FindFirstChild("RevealPoint", true) :: BasePart?
	if point then
		Effects.Burst(point.Position, Config.Rarities[idx].Color, 10 + idx * 8, { Texture = "rbxasset://textures/particles/sparkles_main.dds", Light = 1, Gravity = 2, Speed = 6 + idx })
	end
end

function Effects.OnCaveIn(mode: string)
	if mode == "Warning" then
		Effects.Play("CaveInAlarm")
		Effects.Shake(0.5, 0.6)
	elseif mode == "Collapse" then
		Effects.Play("CaveInAlarm", 0.45)
		Effects.Shake(2.5, 1)
	elseif mode == "Exposed" then
		Effects.Play("RarityReveal", 1.2)
	end
end

return Effects
