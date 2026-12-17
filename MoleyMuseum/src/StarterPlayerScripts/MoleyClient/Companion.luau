-- Little Moley companions follow players who switched one on (attribute Companion).
-- Built and animated locally for every visible player, so the server sends nothing per frame.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MoleyRig = require(ReplicatedStorage:WaitForChild("MoleyShared"):WaitForChild("MoleyRig"))

local Companion = {}

local SCALE = 0.42
local followers: { [Player]: { Model: Model, Pos: Vector3, Yaw: number } } = {}
local folder: Folder

function Companion.Init()
	folder = Instance.new("Folder")
	folder.Name = "ClientCompanions"
	folder.Parent = Workspace
end

local function remove(p: Player)
	local f = followers[p]
	if f then
		f.Model:Destroy()
		followers[p] = nil
	end
end

Players.PlayerRemoving:Connect(remove)

function Companion.Step(dt: number)
	local camera = Workspace.CurrentCamera
	local camPos = if camera then camera.CFrame.Position else Vector3.zero
	for _, p in Players:GetPlayers() do
		local character = p.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local wants = p:GetAttribute("Companion") == true and hrp ~= nil and (hrp.Position - camPos).Magnitude < 200
		local f = followers[p]
		if not wants then
			if f then
				remove(p)
			end
			continue
		end
		local rootPart = hrp :: BasePart
		if not f then
			local m = MoleyRig.Build(SCALE)
			m.Name = "Companion_" .. p.Name
			for _, d in m:GetDescendants() do
				if d:IsA("SpotLight") then
					d.Range = 10
				end
			end
			m.Parent = folder
			f = { Model = m, Pos = rootPart.Position, Yaw = 0 }
			followers[p] = f
		end
		local follower = f :: any
		-- trail behind the player's right shoulder
		local goal = (rootPart.CFrame * CFrame.new(2.4, -2.1, 2.2)).Position
		local d = goal - follower.Pos
		if d.Magnitude > 40 then
			follower.Pos = goal
		else
			follower.Pos += d * math.min(1, dt * 6)
		end
		local look = rootPart.CFrame.LookVector
		if d.Magnitude > 0.5 then
			look = Vector3.new(d.X, 0, d.Z)
		end
		if look.Magnitude > 0.01 then
			follower.Yaw = math.atan2(-look.X, -look.Z)
		end
		local hop = math.abs(math.sin(os.clock() * 8)) * math.clamp(d.Magnitude * 0.15, 0, 0.6)
		follower.Model:PivotTo(CFrame.new(follower.Pos + Vector3.new(0, hop, 0)) * CFrame.Angles(0, follower.Yaw, 0))
	end
end

return Companion
