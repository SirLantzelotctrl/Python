-- Digging input. PC: click a block with the shovel out (hold to keep digging). Touch: tap a block
-- or hold the DIG button, which digs the block in front of / under you. The server re-checks
-- range, exposure and cooldown on every hit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))

local player = Players.LocalPlayer
local mouse = player:GetMouse()
local remotes = ReplicatedStorage:WaitForChild("MoleyRemotes")
local digRemote = remotes:WaitForChild("Dig")

local DigController = {}
DigController.OnSwing = function(_block: BasePart) end

local blocksFolder: Instance
local holding = false
local auto = false
local lastSwing = 0
local highlight: SelectionBox

local function shovel(): Tool?
	local character = player.Character
	if not character then
		return nil
	end
	for _, t in character:GetChildren() do
		if t:IsA("Tool") and t:GetAttribute("MoleyShovel") then
			return t
		end
	end
	return nil
end

local function root(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function isBlock(part: Instance?): boolean
	return part ~= nil and part:IsA("BasePart") and part:IsDescendantOf(blocksFolder)
end

local function inRange(part: BasePart): boolean
	local r = root()
	return r ~= nil and (r.Position - part.Position).Magnitude <= Config.DigRange - 0.5
end

-- Nearest block in front of or under the character.
function DigController.AutoTarget(): BasePart?
	local r = root()
	if not r then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { blocksFolder }
	local look = Vector3.new(r.CFrame.LookVector.X, 0, r.CFrame.LookVector.Z)
	if look.Magnitude < 0.01 then
		look = Vector3.new(0, 0, -1)
	end
	look = look.Unit
	local origin = r.Position
	for _, dir in { look * 5 + Vector3.new(0, -4, 0), Vector3.new(0, -8, 0), look * 6, look * 4 + Vector3.new(0, -7, 0) } do
		local hit = Workspace:Raycast(origin, dir, params)
		if hit and isBlock(hit.Instance) then
			return hit.Instance :: BasePart
		end
	end
	return nil
end

local function swing(block: BasePart?)
	if not block or not isBlock(block) or not inRange(block) then
		return
	end
	local now = os.clock()
	if now - lastSwing < Config.DigCooldown then
		return
	end
	lastSwing = now
	digRemote:FireServer(block)
	local tool = shovel()
	if tool then
		-- the default Animate script plays the tool slash when it sees this value
		local anim = Instance.new("StringValue")
		anim.Name = "toolanim"
		anim.Value = "Slash"
		anim.Parent = tool
		task.delay(0.3, function()
			anim:Destroy()
		end)
	end
	DigController.OnSwing(block)
end

local function pointerTarget(): BasePart?
	local t = mouse.Target
	if isBlock(t) then
		return t :: BasePart
	end
	return nil
end

function DigController.SetHolding(down: boolean)
	holding = down
	if down then
		swing(pointerTarget() or DigController.AutoTarget())
	end
end

function DigController.SetAuto(on: boolean)
	auto = on
end

function DigController.InPit(): boolean
	local r = root()
	return r ~= nil and r.Position.Y < -1.5 and blocksFolder ~= nil
end

function DigController.Init()
	blocksFolder = Workspace:WaitForChild("MoleyMuseum"):WaitForChild("DigPit"):WaitForChild("Blocks")
	highlight = Instance.new("SelectionBox")
	highlight.Name = "DigHighlight"
	highlight.LineThickness = 0.08
	highlight.Color3 = Color3.fromRGB(255, 230, 140)
	highlight.SurfaceTransparency = 0.85
	highlight.SurfaceColor3 = Color3.fromRGB(255, 230, 140)
	highlight.Parent = player:WaitForChild("PlayerGui")

	-- Tool activation (click / tap with the shovel out)
	local function hookTool(tool: Instance)
		if tool:IsA("Tool") and tool:GetAttribute("MoleyShovel") then
			tool.Activated:Connect(function()
				holding = true
				swing(pointerTarget() or DigController.AutoTarget())
			end)
			tool.Deactivated:Connect(function()
				holding = false
			end)
			tool.Unequipped:Connect(function()
				holding = false
			end)
		end
	end
	local function hookCharacter(character: Model)
		character.ChildAdded:Connect(hookTool)
		for _, c in character:GetChildren() do
			hookTool(c)
		end
	end
	player.CharacterAdded:Connect(hookCharacter)
	if player.Character then
		hookCharacter(player.Character)
	end
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			-- the DIG button keeps its own state
			if not UserInputService.TouchEnabled then
				holding = false
			end
		end
	end)
end

-- Called every frame by the client main loop.
function DigController.Step()
	local hover = if shovel() then pointerTarget() else nil
	if hover and not inRange(hover) then
		hover = nil
	end
	if not hover and (auto or holding) then
		hover = DigController.AutoTarget()
	end
	highlight.Adornee = hover
	if holding then
		swing(pointerTarget() or DigController.AutoTarget())
	elseif auto then
		swing(DigController.AutoTarget())
	end
end

return DigController
