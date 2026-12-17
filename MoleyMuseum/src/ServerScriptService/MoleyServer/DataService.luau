--!strict
-- Player save data. DataStore with a simple session lock, autosave and BindToClose.
-- If DataStores are unavailable (e.g. Studio without API access) players get a temporary
-- profile and a single info line is printed; nothing errors.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local DataService = {}

local STORE_NAME = "MoleyMuseum_Players_v1"
local AUTOSAVE_SECONDS = 90
local LOCK_EXPIRY = 180

local store: DataStore? = nil
local storeAvailable = true
local profiles: { [Player]: any } = {}
local dirty: { [Player]: boolean } = {}
local sessionId = HttpService:GenerateGUID(false)
local infoPrinted = false

local function defaultData()
	return {
		Version = 1,
		Tickets = 0,
		TotalTickets = 0,
		Shovel = 1,
		Backpack = 1,
		BackpackItems = {},
		Vault = {},
		Displayed = {},
		Stats = { Playtime = 0, Fossils = 0, Blocks = 0, Cleaned = 0 },
		Onboarding = { RareGiven = false, ShovelGift = false, StarterPieces = 0 },
		Prestige = 0,
		Companion = false,
		Receipts = {},
		Boosts = { FossilFinderUntil = 0 },
		NextId = 1,
	}
end

-- Fill in any fields added after a profile was first saved.
local function reconcile(data: any, template: any)
	for k, v in template do
		if data[k] == nil then
			data[k] = if type(v) == "table" then table.clone(v) else v
		elseif type(v) == "table" and type(data[k]) == "table" and next(v) ~= nil and #v == 0 then
			reconcile(data[k], v)
		end
	end
end

local function noStore(reason: string)
	storeAvailable = false
	if not infoPrinted then
		infoPrinted = true
		print("[MoleyMuseum] Saving is off for this session (" .. reason .. "). In Studio: Game Settings > Security > Enable Studio Access to API Services.")
	end
end

function DataService.Init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		noStore("DataStore unavailable")
	end
end

function DataService.Load(player: Player): any
	local data = nil
	if store and storeAvailable then
		local key = "u_" .. player.UserId
		for attempt = 1, 4 do
			local ok, err = pcall(function()
				(store :: DataStore):UpdateAsync(key, function(old)
					old = old or defaultData()
					local lock = old._Lock
					if lock and lock.Session ~= sessionId and os.time() - (lock.Time or 0) < LOCK_EXPIRY and attempt < 4 then
						data = nil
						return nil -- another server still holds it; retry
					end
					old._Lock = { Session = sessionId, Time = os.time() }
					data = old
					return old
				end)
			end)
			if not ok then
				local msg = tostring(err)
				if string.find(msg, "API Services") or string.find(msg, "403") or string.find(msg, "not allowed") or RunService:IsStudio() then
					noStore(msg:sub(1, 80))
					break
				end
				warn("[MoleyMuseum] load failed for " .. player.Name .. ": " .. msg)
			end
			if data then
				break
			end
			task.wait(3)
		end
	end
	if not data then
		data = defaultData()
		data._Temporary = true
	end
	reconcile(data, defaultData())
	if not player.Parent then
		return nil
	end
	profiles[player] = data
	return data
end

function DataService.Get(player: Player): any
	return profiles[player]
end

function DataService.MarkDirty(player: Player)
	dirty[player] = true
end

-- Returns true when written, false when the write failed, nil when saving is off.
function DataService.Save(player: Player, release: boolean?): boolean?
	local data = profiles[player]
	if not data or data._Temporary or not store or not storeAvailable then
		return nil
	end
	local key = "u_" .. player.UserId
	local written = false
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync(key, function(old)
			if old and old._Lock and old._Lock.Session ~= sessionId then
				written = false
				return nil -- someone else took over; never overwrite their data
			end
			written = true
			local copy = table.clone(data)
			copy._Lock = if release then nil else { Session = sessionId, Time = os.time() }
			copy._Temporary = nil
			return copy
		end)
	end)
	if ok and written then
		dirty[player] = nil
		return true
	end
	warn("[MoleyMuseum] save failed for " .. player.Name .. ": " .. (if ok then "session lock lost" else tostring(err)))
	return false
end

function DataService.Release(player: Player)
	DataService.Save(player, true)
	profiles[player] = nil
	dirty[player] = nil
end

function DataService.NewId(data: any): string
	local id = "f" .. data.NextId
	data.NextId += 1
	return id
end

function DataService.StartAutosave()
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player in profiles do
				task.spawn(DataService.Save, player, false)
			end
		end
	end)
	game:BindToClose(function()
		local threads = 0
		for player in profiles do
			threads += 1
			task.spawn(function()
				DataService.Save(player, true)
				threads -= 1
			end)
		end
		local t = os.clock()
		while threads > 0 and os.clock() - t < 25 do
			task.wait(0.1)
		end
	end)
end

function DataService.IsSaving(): boolean
	return store ~= nil and storeAvailable
end

-- Players who joined before Init finished
function DataService.ForEachLoaded(fn: (Player, any) -> ())
	for p, d in profiles do
		fn(p, d)
	end
end

local _ = Players
return DataService
