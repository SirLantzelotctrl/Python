-- Cave-in event every 10 minutes: a warning, the pit refills (burying anyone inside, who pops
-- back out on top), and a handful of glowing blocks with guaranteed Rare+ fossils for 60 seconds.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("MoleyShared")
local Config = require(Shared:WaitForChild("Config"))

local DigService = require(script.Parent.DigService)
local Remotes = require(script.Parent.Remotes)

local CaveInService = {}

local root: Instance
local nextAt = 0
local running = false
local rng = Random.new()

local function setNext(seconds: number)
	nextAt = Workspace:GetServerTimeNow() + seconds
	root:SetAttribute("NextCaveIn", nextAt)
end

function CaveInService.Run()
	if running then
		return false
	end
	running = true
	local cfg = Config.CaveIn
	root:SetAttribute("CaveInState", "Warning")
	Remotes.FireAll("CaveIn", "Warning", cfg.WarningSeconds)
	task.wait(cfg.WarningSeconds)

	root:SetAttribute("CaveInState", "Collapse")
	Remotes.FireAll("CaveIn", "Collapse", 0)
	-- Players in the pit are buried: they pop out on top of the refilled ground, same X/Z.
	local buried = {}
	for _, p in Players:GetPlayers() do
		local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp and DigService.InPit(hrp.Position) and hrp.Position.Y < -1 then
			table.insert(buried, p)
			p.Character:PivotTo(CFrame.new(hrp.Position.X, 4, hrp.Position.Z))
		end
	end
	DigService.RefillAll()
	for _, p in buried do
		Remotes.Fire("Effect", p, "Buried")
	end

	-- Special blocks: in the top two rows so everyone can reach them quickly.
	local candidates = {}
	for _, c in DigService.TopRowCells() do
		table.insert(candidates, c)
	end
	for i = #candidates, 2, -1 do
		local j = rng:NextInteger(1, i)
		candidates[i], candidates[j] = candidates[j], candidates[i]
	end
	for i = 1, math.min(cfg.SpecialBlocks, #candidates) do
		DigService.MakeSpecial(candidates[i])
	end
	root:SetAttribute("CaveInState", "Exposed")
	root:SetAttribute("CaveInEndsAt", Workspace:GetServerTimeNow() + cfg.ExposedSeconds)
	Remotes.FireAll("CaveIn", "Exposed", cfg.ExposedSeconds)
	task.wait(cfg.ExposedSeconds)

	for _, c in DigService.SpecialCells() do
		DigService.ClearSpecial(c)
	end
	root:SetAttribute("CaveInState", "Idle")
	Remotes.FireAll("CaveIn", "End", 0)
	setNext(cfg.IntervalSeconds)
	running = false
	return true
end

-- Instant Cave-In product: starts now if none is running.
function CaveInService.TriggerNow(): boolean
	if running then
		return false
	end
	task.spawn(CaveInService.Run)
	return true
end

function CaveInService.IsRunning(): boolean
	return running
end

function CaveInService.Init()
	root = Workspace:WaitForChild("MoleyMuseum")
	root:SetAttribute("CaveInState", "Idle")
	setNext(Config.CaveIn.IntervalSeconds)
	task.spawn(function()
		while true do
			task.wait(1)
			if not running and Workspace:GetServerTimeNow() >= nextAt - Config.CaveIn.WarningSeconds then
				local ok, err = pcall(CaveInService.Run)
				if not ok then
					warn("[MoleyMuseum] cave-in: " .. tostring(err))
					running = false
					setNext(Config.CaveIn.IntervalSeconds)
				end
			end
		end
	end)
end

return CaveInService
