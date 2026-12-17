--[[
	Moley Bridge - Roblox Studio plugin
	Connects Studio to the Moley Bridge server on this computer (http://localhost:47800) so a
	coding agent can run Luau in the open place, start Play tests and read the Output.

	- Talks to 127.0.0.1 only, and every request carries a secret token.
	- Toolbar button "Moley Bridge" turns it on and off (remembered between sessions).
	- Runs in Edit, and during Play tests also on the server and client, so their Output is captured.
]]

local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local RunService = game:GetService("RunService")
local StudioTestService = game:GetService("StudioTestService")

local BASE = "http://localhost:47800" -- Studio blocks IP literals such as 127.0.0.1
local TOKEN = "__MOLEY_BRIDGE_TOKEN__"
local SETTING = "MoleyBridgeEnabled"

local ctx = RunService:IsEdit() and "edit" or (RunService:IsServer() and "server" or "client")
local running = true
local enabled = plugin:GetSetting(SETTING)
if enabled == nil then
	enabled = true
end

local function request(method, path, body)
	local ok, res = pcall(HttpService.RequestAsync, HttpService, {
		Url = BASE .. path,
		Method = method,
		Headers = { ["X-Bridge-Token"] = TOKEN, ["Content-Type"] = "application/json" },
		Body = body and HttpService:JSONEncode(body) or nil,
	})
	if ok and res.Success then
		return true, (res.Body ~= "" and HttpService:JSONDecode(res.Body) or {})
	end
	return false, ok and (res.StatusCode .. " " .. res.StatusMessage) or tostring(res)
end

-- Toolbar button (Edit only)
if ctx == "edit" then
	local ok, err = pcall(function()
		local toolbar = plugin:CreateToolbar("Moley Bridge")
		local button = toolbar:CreateButton("Moley Bridge", "Let the coding agent run code in this place (on/off)", "rbxasset://textures/StudioToolbox/AssetPreview/Run.png")
		button.ClickableWhenViewportHidden = true
		button:SetActive(enabled)
		button.Click:Connect(function()
			enabled = not enabled
			plugin:SetSetting(SETTING, enabled)
			button:SetActive(enabled)
			print("[MoleyBridge] " .. (enabled and "ON" or "OFF"))
		end)
	end)
	if not ok then
		warn("[MoleyBridge] toolbar: " .. tostring(err))
	end
end

-- Forward Output lines in batches. In Play contexts, first send what was printed before this
-- plugin started (game scripts usually print their startup lines before plugins run).
local pending = {}
if ctx ~= "edit" then
	local okHistory, history = pcall(function()
		return LogService:GetLogHistory()
	end)
	if okHistory then
		for _, entry in history do
			table.insert(pending, { msg = entry.message, type = entry.messageType.Name })
		end
	end
end
LogService.MessageOut:Connect(function(message, messageType)
	if enabled and #pending < 2000 then
		table.insert(pending, { msg = message, type = messageType.Name })
	end
end)
task.spawn(function()
	while running do
		task.wait(0.4)
		if enabled and #pending > 0 then
			local batch = pending
			pending = {}
			request("POST", "/log", { ctx = ctx, messages = batch })
		end
	end
end)

-- During a bridge-started Play test, the server ends the test after the requested time.
if ctx == "server" then
	local okArgs, args = pcall(function()
		return StudioTestService:GetTestArgs()
	end)
	if okArgs and type(args) == "table" and type(args.MoleyBridgeSeconds) == "number" then
		task.delay(args.MoleyBridgeSeconds, function()
			pcall(function()
				StudioTestService:EndTest("finished after " .. args.MoleyBridgeSeconds .. "s")
			end)
		end)
	end
end

local function runCommand(cmd)
	local result = { id = cmd.id, ok = false }
	local fn, compileErr
	local hasLoadstring = pcall(function()
		fn, compileErr = loadstring(cmd.code, "=" .. (cmd.name or "chunk"))
	end)
	if not hasLoadstring then
		-- Play mode has no loadstring: compile through a throwaway ModuleScript instead.
		local okModule, moduleResult = pcall(function()
			local m = Instance.new("ModuleScript")
			m.Name = "MoleyBridgeChunk"
			m.Source = "return function(...)\n" .. cmd.code .. "\nend"
			local f = require(m)
			m:Destroy()
			return f
		end)
		if okModule then
			fn = moduleResult
		else
			compileErr = moduleResult
		end
	end
	if not fn then
		result.error = "compile error: " .. tostring(compileErr)
		return result
	end
	local packed = table.pack(xpcall(fn, debug.traceback))
	if packed[1] then
		local parts = {}
		for i = 2, packed.n do
			table.insert(parts, tostring(packed[i]))
		end
		result.ok = true
		result.value = table.concat(parts, "\t")
	else
		result.error = tostring(packed[2])
	end
	return result
end

-- Command loop (long-poll)
if ctx == "edit" then
	print("[MoleyBridge] loaded (" .. (enabled and "ON" or "OFF") .. "), connecting to " .. BASE .. " ... if Studio asks to allow HTTP requests to localhost, click Allow")
end
task.spawn(function()
	local connected = false
	local failures = 0
	while running do
		if not enabled then
			task.wait(1)
		else
			local ok, data = request("GET", "/poll?ctx=" .. ctx)
			if ok then
				if not connected then
					connected = true
					if ctx == "edit" then
						print("[MoleyBridge] connected")
					end
				end
				if data.id then
					task.spawn(function()
						local res = runCommand(data)
						request("POST", "/result", res)
					end)
				end
			else
				failures += 1
				if ctx == "edit" and (connected or failures == 1 or failures % 20 == 0) then
					warn("[MoleyBridge] cannot reach the bridge server: " .. tostring(data))
				end
				connected = false
				task.wait(3)
			end
		end
	end
end)

plugin.Unloading:Connect(function()
	running = false
end)
