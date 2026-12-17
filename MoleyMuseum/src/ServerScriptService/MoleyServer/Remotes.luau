--!strict
-- Creates every RemoteEvent and wraps each client->server handler with a per-player rate limit
-- (token bucket from Config.RateLimits) and an error guard. Nothing a client sends is trusted:
-- handlers validate their own arguments.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("MoleyShared"):WaitForChild("Config"))

local Remotes = {}

local CLIENT_TO_SERVER = {
	"Dig", "Clean", "Display", "Undisplay", "Sell", "BuyShovel", "BuyBackpack", "Surface",
	"RequestState", "Prestige", "EquipCompanion", "BuyProduct",
}
local SERVER_TO_CLIENT = { "State", "Reveal", "Toast", "Effect", "CaveIn", "OpenPanel" }

local folder: Folder
local events: { [string]: RemoteEvent } = {}
local buckets: { [Player]: { [string]: { tokens: number, last: number } } } = {}
local warned: { [Player]: { [string]: number } } = {}

local function allow(player: Player, name: string): boolean
	local limit = Config.RateLimits[name]
	if not limit then
		return false -- every remote must have a limit
	end
	local perPlayer = buckets[player]
	if not perPlayer then
		perPlayer = {}
		buckets[player] = perPlayer
	end
	local now = os.clock()
	local b = perPlayer[name]
	if not b then
		b = { tokens = limit.Burst, last = now }
		perPlayer[name] = b
	end
	b.tokens = math.min(limit.Burst, b.tokens + (now - b.last) * limit.Rate)
	b.last = now
	if b.tokens >= 1 then
		b.tokens -= 1
		return true
	end
	return false
end

function Remotes.Init()
	local existing = ReplicatedStorage:FindFirstChild("MoleyRemotes")
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "MoleyRemotes"
	for _, name in CLIENT_TO_SERVER do
		local e = Instance.new("RemoteEvent")
		e.Name = name
		e.Parent = folder
		events[name] = e
	end
	for _, name in SERVER_TO_CLIENT do
		local e = Instance.new("RemoteEvent")
		e.Name = name
		e.Parent = folder
		events[name] = e
	end
	folder.Parent = ReplicatedStorage
	Players.PlayerRemoving:Connect(function(p)
		buckets[p] = nil
		warned[p] = nil
	end)
end

-- handler(player, ...) runs only if the player is within the rate limit.
function Remotes.On(name: string, handler: (Player, ...any) -> ())
	local e = events[name]
	assert(e and table.find(CLIENT_TO_SERVER, name), "unknown client remote " .. name)
	e.OnServerEvent:Connect(function(player, ...)
		if not allow(player, name) then
			local w = warned[player] or {}
			warned[player] = w
			w[name] = (w[name] or 0) + 1
			return
		end
		local ok, err = pcall(handler, player, ...)
		if not ok then
			warn(string.format("[MoleyMuseum] %s handler error for %s: %s", name, player.Name, tostring(err)))
		end
	end)
end

function Remotes.Fire(name: string, player: Player, ...: any)
	events[name]:FireClient(player, ...)
end

function Remotes.FireAll(name: string, ...: any)
	events[name]:FireAllClients(...)
end

function Remotes.Toast(player: Player, text: string, kind: string?)
	events.Toast:FireClient(player, text, kind or "info")
end

-- For tests: how many calls were dropped by the rate limiter.
function Remotes.DroppedCount(player: Player, name: string): number
	local w = warned[player]
	return w and w[name] or 0
end

return Remotes
