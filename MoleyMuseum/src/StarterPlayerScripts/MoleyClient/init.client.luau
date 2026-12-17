-- Moley Museum client entry point: builds the HUD and panels, wires server events and runs the
-- per-frame steps (digging, visitors, companions, HUD timers).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
Workspace:WaitForChild("MoleyMuseum")
local remotes = ReplicatedStorage:WaitForChild("MoleyRemotes")
local Config = require(ReplicatedStorage:WaitForChild("MoleyShared"):WaitForChild("Config"))

local Hud = require(script.Hud)
local Panels = require(script.Panels)
local DigController = require(script.DigController)
local Visitors = require(script.Visitors)
local Effects = require(script.Effects)
local Companion = require(script.Companion)

local screen = Hud.Build()
Panels.Build(screen)
Effects.Init()
DigController.Init()
Visitors.Init()
Companion.Init()

Hud.OnMenu = Panels.Open
Hud.OnDigPressed = DigController.SetHolding
Hud.OnAutoToggle = DigController.SetAuto
Hud.OnSurface = function()
	remotes.Surface:FireServer()
end
Panels.OnReveal = Effects.OnReveal

local state: any = nil

local function tipFor(s: any): string
	if not s then
		return "Loading your museum..."
	end
	local displayed = 0
	for _ in s.Displayed do
		displayed += 1
	end
	local cap = (player:GetAttribute("BackpackCapacity") or 4) :: number
	if s.Stats.Fossils == 0 then
		return "Head into the Dig Pit and dig with your shovel!"
	elseif #s.BackpackItems >= cap then
		return "Backpack full! Take your fossils to the Cleaning Table."
	elseif #s.BackpackItems > 0 and #s.Vault == 0 then
		return "Clean your fossils at the Cleaning Table to reveal their rarity."
	elseif #s.Vault > displayed and displayed < s.PedestalCount then
		return "Open Museum and Display your fossils to earn Tickets!"
	elseif s.Shovel < #Config.Shovels and s.Tickets >= Config.Shovels[s.Shovel + 1].Price then
		return "You can afford a better shovel at Moley's Shop!"
	elseif #s.CompletedSets == 0 then
		return "Find all 4 pieces of a skeleton for +50% income."
	end
	return ""
end

remotes.State.OnClientEvent:Connect(function(s)
	state = s
	Panels.State = s
	Panels.Render()
	Hud.SetAutoAvailable(s.Passes ~= nil and s.Passes.AutoDig == true)
	Hud.SetTip(tipFor(s))
end)
remotes.Toast.OnClientEvent:Connect(Hud.Toast)
remotes.Reveal.OnClientEvent:Connect(function(fossils)
	Panels.Close()
	Panels.Reveal(fossils)
end)
remotes.Effect.OnClientEvent:Connect(Effects.OnEffect)
remotes.OpenPanel.OnClientEvent:Connect(function(name)
	if type(name) == "string" then
		Panels.Open(name)
	end
end)
remotes.CaveIn.OnClientEvent:Connect(function(mode, seconds)
	Hud.CaveIn(mode, seconds or 0)
	Effects.OnCaveIn(mode)
	if mode == "End" then
		Hud.CaveIn("Idle", 0)
	elseif mode == "Exposed" then
		Hud.Toast("Glowing fossils exposed in the pit! Guaranteed Rare or better!", "great")
	end
end)

-- If a cave-in is already running when we join, show it.
local rootModel = Workspace.MoleyMuseum
local caveState = rootModel:GetAttribute("CaveInState")
if caveState == "Exposed" then
	local endsAt = (rootModel:GetAttribute("CaveInEndsAt") or 0) :: number
	Hud.CaveIn("Exposed", endsAt - Workspace:GetServerTimeNow())
end

local hudTimer = 0
RunService.Heartbeat:Connect(function(dt)
	DigController.Step()
	Visitors.Step(dt)
	Companion.Step(dt)
	hudTimer += dt
	if hudTimer >= 0.25 then
		hudTimer = 0
		Hud.Tick()
		Hud.SetInPit(DigController.InPit())
		if state then
			Hud.SetTip(tipFor(state))
		end
	end
end)

remotes.RequestState:FireServer()
print("[MoleyMuseum] client ready")
