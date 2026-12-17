-- Studio-only automated playtest. Creates ServerStorage.MoleyTestHook (a BindableFunction) so
-- tools can drive the real game loop: dig with the real rules, clean, display, read income.
-- Never created on live servers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("MoleyShared"):WaitForChild("Config"))

local TestHook = {}

function TestHook.Init(services: { [string]: any })
	if not RunService:IsStudio() then
		return
	end
	local Dig = services.DigService
	local Inventory = services.InventoryService
	local Data = services.DataService
	local Income = services.IncomeService
	local CaveIn = services.CaveInService
	local Plots = services.PlotService

	local function firstPlayer(): Player?
		for _ = 1, 100 do
			local p = Players:GetPlayers()[1]
			if p and Data.Get(p) and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
				return p
			end
			task.wait(0.1)
		end
		return nil
	end

	local function root(p: Player): BasePart
		return p.Character:FindFirstChild("HumanoidRootPart") :: BasePart
	end

	local commands = {}

	-- Dig until `goal` fossils are in the backpack (or `maxBlocks` blocks are broken).
	function commands.dig(goal: number?, maxBlocks: number?)
		local p = firstPlayer()
		if not p then
			return "no player"
		end
		local data = Data.Get(p)
		local pit = Workspace.MoleyMuseum.DigPit
		local origin = pit:GetAttribute("Origin") :: Vector3
		local half = (pit:GetAttribute("Grid") :: number) * (pit:GetAttribute("BlockSize") :: number) / 2
		p.Character:PivotTo(CFrame.new(origin + Vector3.new(half, 4, half)))
		task.wait(0.5)
		local broken, hits, refused = 0, 0, {}
		local target = goal or 3
		local limit = maxBlocks or 40
		while #data.BackpackItems < target and broken < limit do
			local best, bestDist = nil, math.huge
			for _, c in Dig.ExposedCells() do
				local d = (c.Part.Position - root(p).Position).Magnitude
				if d < bestDist then
					best, bestDist = c, d
				end
			end
			if not best then
				break
			end
			if bestDist > Config.DigRange - 1 then
				p.Character:PivotTo(CFrame.new(best.Part.Position + Vector3.new(0, 4, 0)))
				task.wait(0.4)
			end
			local ok, result = Dig.Hit(p, best.Part)
			hits += 1
			if not ok then
				refused[result] = (refused[result] or 0) + 1
				if result == "cooldown" then
					task.wait(Config.DigCooldown)
				else
					task.wait(0.1)
				end
			elseif result == "broke" then
				broken += 1
			end
			task.wait(Config.DigCooldown + 0.02)
		end
		local why = {}
		for k, v in refused do
			table.insert(why, k .. "=" .. v)
		end
		return string.format("broke %d blocks in %d hits, backpack %d/%d, refused {%s}", broken, hits, #data.BackpackItems,
			Config.Backpacks[data.Backpack].Capacity, table.concat(why, ","))
	end

	function commands.clean()
		local p = firstPlayer()
		if not p then
			return "no player"
		end
		local point = Workspace.MoleyMuseum.CleaningTable:FindFirstChild("InteractPoint", true) :: BasePart
		p.Character:PivotTo(point.CFrame * CFrame.new(0, 0, -3))
		task.wait(0.4)
		Inventory.Clean(p)
		local data = Data.Get(p)
		local list = {}
		for _, f in data.Vault do
			table.insert(list, f.Rarity .. " " .. f.Set .. " " .. f.Piece)
		end
		return "vault: " .. table.concat(list, "; ")
	end

	function commands.display()
		local p = firstPlayer()
		if not p then
			return "no player"
		end
		local data = Data.Get(p)
		for _, f in data.Vault do
			Inventory.Display(p, f.Id)
		end
		task.wait(1.5)
		local n = 0
		for _ in data.Displayed do
			n += 1
		end
		local plot = Plots.GetPlot(p)
		return string.format("displayed %d, income %d/s, tickets %d, visitors %s, sets %d", n, Income.IncomeOf(p), data.Tickets,
			tostring(plot and plot:GetAttribute("Visitors")), #Plots.CompletedSets(data))
	end

	function commands.give(tickets: number)
		local p = firstPlayer()
		if p then
			Inventory.AddTickets(p, tickets or 1000)
			Inventory.SendState(p)
		end
		return "ok"
	end

	function commands.buy()
		local p = firstPlayer()
		if not p then
			return "no player"
		end
		local data = Data.Get(p)
		local before = data.Shovel .. "/" .. data.Backpack
		Inventory.BuyShovel(p, data.Shovel + 1)
		Inventory.BuyBackpack(p, data.Backpack + 1)
		task.wait(0.5)
		local tool = p.Character:FindFirstChildOfClass("Tool") or p.Backpack:FindFirstChildOfClass("Tool")
		return "shovel/backpack " .. before .. " -> " .. data.Shovel .. "/" .. data.Backpack .. ", tool " .. tostring(tool and tool.Name)
	end

	function commands.cavein()
		return "started " .. tostring(CaveIn.TriggerNow())
	end

	function commands.state()
		local p = firstPlayer()
		if not p then
			return "no player"
		end
		local data = Data.Get(p)
		return string.format("tickets %d, shovel %d, backpack %d items %d, vault %d, playtime %d, prestige %d, cave %s",
			data.Tickets, data.Shovel, data.Backpack, #data.BackpackItems, #data.Vault, data.Stats.Playtime, data.Prestige,
			tostring(Workspace.MoleyMuseum:GetAttribute("CaveInState")))
	end

	local hook = Instance.new("BindableFunction")
	hook.Name = "MoleyTestHook"
	hook.OnInvoke = function(name: string, ...)
		local fn = commands[name]
		if not fn then
			return "unknown command " .. tostring(name)
		end
		local ok, result = pcall(fn, ...)
		return if ok then result else "ERROR " .. tostring(result)
	end
	local old = ServerStorage:FindFirstChild("MoleyTestHook")
	if old then
		old:Destroy()
	end
	hook.Parent = ServerStorage
end

return TestHook
