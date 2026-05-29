--!strict
-- runner.luau
-- Runs a Luau script file with Roblox-like globals:
--   game, script, _G, print, warn, require, tick, task,
--   HttpService (JSONEncode/JSONDecode/GetAsync/PostAsync/RequestAsync),
--   RunService, DateTime, Lune (escape hatch to all @lune/* modules)
--
-- Usage:
--   lune run runner.luau <path/to/script.luau>
--   lune run runner.luau scripts/hello.luau

local luau = require("@lune/luau")
local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local stdio = require("@lune/stdio")
local taskLib = require("@lune/task")
local datetime = require("@lune/datetime")
local regex = require("@lune/regex")

-- ─── Types ────────────────────────────────────────────────────────────────────

type Instance = {
	Name: string,
	ClassName: string,
	Parent: Instance?,
	[string]: any,
}

-- ─── HttpService ─────────────────────────────────────────────────────────────
-- Mirrors the Roblox HttpService API. JSON methods use @lune/serde,
-- HTTP methods use @lune/net.

type RequestOptions = {
	Url: string,
	Method: string?,
	Headers: { [string]: string }?,
	Body: string?,
}

type ResponseInfo = {
	Success: boolean,
	StatusCode: number,
	StatusMessage: string,
	Headers: { [string]: string },
	Body: string,
}

local HttpService = {
	Name = "HttpService",
	ClassName = "HttpService",

	-- ── JSON ──────────────────────────────────────────────────────────────
	JSONEncode = function(_self: any, value: any, _humanReadable: boolean?): string
		return serde.encode("json", value)
	end,

	JSONDecode = function(_self: any, json: string): any
		return serde.decode("json", json)
	end,

	-- ── HTTP ──────────────────────────────────────────────────────────────
	-- GetAsync(url, noCache?, headers?) → body string
	GetAsync = function(_self: any, url: string, _noCache: boolean?, headers: { [string]: string }?): string
		local res = net.request({
			url = url,
			method = "GET",
			headers = headers,
		})
		if not res.ok then
			error(string.format("HttpService:GetAsync failed — %d %s", res.statusCode, res.statusMessage))
		end
		return res.body
	end,

	-- PostAsync(url, data, contentType?, compress?, headers?) → body string
	-- contentType defaults to "ApplicationJson" (Roblox enum name accepted as string)
	PostAsync = function(
		_self: any,
		url: string,
		data: string,
		contentType: string?,
		_compress: boolean?,
		headers: { [string]: string }?
	): string
		local ct = contentType or "application/json"
		-- Accept Roblox enum-style names
		if ct == "ApplicationJson" or ct == "Enum.HttpContentType.ApplicationJson" then
			ct = "application/json"
		elseif ct == "TextPlain" or ct == "Enum.HttpContentType.TextPlain" then
			ct = "text/plain"
		elseif ct == "TextXml" or ct == "Enum.HttpContentType.TextXml" then
			ct = "text/xml"
		elseif ct == "FormUrlEncoded" or ct == "Enum.HttpContentType.FormUrlEncoded" then
			ct = "application/x-www-form-urlencoded"
		end
		local mergedHeaders: { [string]: string } = { ["Content-Type"] = ct }
		if headers then
			for k, v in headers do
				mergedHeaders[k] = v
			end
		end
		local res = net.request({
			url = url,
			method = "POST",
			headers = mergedHeaders,
			body = data,
		})
		if not res.ok then
			error(string.format("HttpService:PostAsync failed — %d %s", res.statusCode, res.statusMessage))
		end
		return res.body
	end,

	-- RequestAsync({Url, Method, Headers, Body}) → {Success, StatusCode, StatusMessage, Headers, Body}
	RequestAsync = function(_self: any, options: RequestOptions): ResponseInfo
		local res = net.request({
			url = options.Url,
			method = options.Method or "GET",
			headers = options.Headers,
			body = options.Body,
		})
		return {
			Success = res.ok,
			StatusCode = res.statusCode,
			StatusMessage = res.statusMessage,
			Headers = res.headers,
			Body = res.body,
		}
	end,

	GenerateGUID = function(_self: any, _wrapInCurlyBraces: boolean?): string
		-- Simple pseudo-GUID using os.time + math.random
		math.randomseed(os.clock() * 1e9)
		local t = { "xxxxxxxx", "xxxx", "4xxx", "yxxx", "xxxxxxxxxxxx" }
		local function sub(s: string): string
			return (
				string.gsub(s, "[xy]", function(c: string): string
					local v = (c == "x") and math.random(0, 15) or math.random(8, 11)
					return string.format("%x", v)
				end)
			)
		end
		local guid = sub(t[1]) .. "-" .. sub(t[2]) .. "-" .. sub(t[3]) .. "-" .. sub(t[4]) .. "-" .. sub(t[5])
		return guid
	end,
}

-- ─── RunService ───────────────────────────────────────────────────────────────
-- Returns server-context values — useful for packages that branch on IsServer/IsClient.

local RunService = {
	Name = "RunService",
	ClassName = "RunService",

	IsServer = function(_self: any): boolean
		return true
	end,
	IsClient = function(_self: any): boolean
		return false
	end,
	IsStudio = function(_self: any): boolean
		return false
	end,
	IsRunning = function(_self: any): boolean
		return true
	end,
	IsEdit = function(_self: any): boolean
		return false
	end,
}

-- ─── Mock Service / Instance Factory ─────────────────────────────────────────

local function makeInstance(className: string, name: string): Instance
	local inst: Instance = {
		Name = name,
		ClassName = className,
		Parent = nil,
	}
	return setmetatable(inst :: any, {
		__index = function(_self: any, key: string): any
			-- Unknown property access returns nil gracefully
			return nil
		end,
		__tostring = function(_self: any): string
			return name
		end,
	}) :: any
end

-- ─── Mock `game` DataModel ────────────────────────────────────────────────────

local cachedServices: { [string]: Instance } = {}

local game = {
	Name = "Game",
	ClassName = "DataModel",
	-- Common pre-built services
	Workspace = makeInstance("Workspace", "Workspace"),
	Players = makeInstance("Players", "Players"),
	Lighting = makeInstance("Lighting", "Lighting"),
	ReplicatedStorage = makeInstance("ReplicatedStorage", "ReplicatedStorage"),
	ServerScriptService = makeInstance("ServerScriptService", "ServerScriptService"),
	StarterGui = makeInstance("StarterGui", "StarterGui"),
	StarterPack = makeInstance("StarterPack", "StarterPack"),
	SoundService = makeInstance("SoundService", "SoundService"),
	-- Rich service implementations (not plain mocks)
	HttpService = HttpService,
	RunService = RunService,

	GetService = function(self: any, serviceName: string): Instance
		if not cachedServices[serviceName] then
			-- Use the pre-built one if it exists, otherwise create a new service
			local prebuilt = rawget(self, serviceName)
			cachedServices[serviceName] = (prebuilt ~= nil) and prebuilt or makeInstance(serviceName, serviceName)
		end
		return cachedServices[serviceName]
	end,

	FindService = function(self: any, serviceName: string): Instance?
		return rawget(self, serviceName) or cachedServices[serviceName]
	end,
}

-- ─── Shared _G Table ─────────────────────────────────────────────────────────
-- All scripts loaded by this runner share the same _G reference.

local sharedG: { [string]: any } = {}

-- ─── Custom print / warn / error ─────────────────────────────────────────────

local function makeLogger(tag: string, color: string)
	return function(...: any)
		stdio.write(stdio.color(color :: any) .. tag .. stdio.color("reset") .. " ")
		local parts: { string } = {}
		for _, v in { ... } do
			table.insert(parts, tostring(v))
		end
		print(table.concat(parts, "\t"))
	end
end

local customPrint = makeLogger("[print]", "cyan")
local customWarn = makeLogger("[warn] ", "yellow")

-- ─── Custom require ───────────────────────────────────────────────────────────
-- Delegates to Lune's native require so @lune/* and relative paths both work.

local function customRequire(path: string): any
	return require(path) :: any
end

-- ─── Script Instance Factory ──────────────────────────────────────────────────

local function makeScriptObject(name: string, parent: Instance?): Instance
	return {
		Name = name,
		ClassName = "Script",
		Parent = parent,
	}
end

-- ─── Environment Builder ──────────────────────────────────────────────────────

local function buildEnv(scriptName: string): { [string]: any }
	return {
		-- Core Roblox globals
		game = game,
		workspace = game.Workspace,
		script = makeScriptObject(scriptName, game.ServerScriptService),
		_G = sharedG,

		-- Output
		print = customPrint,
		warn = customWarn,

		-- Require passes through to Lune native require
		require = customRequire,

		-- tick() — Unix time in seconds, matching Roblox's tick()
		tick = function(): number
			return datetime.now().unixTimestamp
		end,

		-- task global — full Roblox task library backed by @lune/task
		task = {
			wait = function(n: number?): number
				return taskLib.wait(n :: any)
			end,
			spawn = function(fn: (...any) -> (), ...: any)
				taskLib.spawn(fn, ...)
			end,
			delay = function(t: number, fn: (...any) -> (), ...: any)
				taskLib.delay(t, fn, ...)
			end,
			defer = function(fn: (...any) -> (), ...: any)
				taskLib.defer(fn, ...)
			end,
			cancel = function(thread: thread)
				taskLib.cancel(thread)
			end,
		},

		-- Roblox-style bare task shims (wait / spawn / delay still work at top level)
		wait = function(n: number?): number
			return taskLib.wait(n :: any)
		end,
		spawn = function(fn: (...any) -> (), ...: any)
			taskLib.spawn(fn, ...)
		end,
		delay = function(t: number, fn: (...any) -> (), ...: any)
			taskLib.delay(t, fn, ...)
		end,

		-- DateTime global (Roblox-like, backed by @lune/datetime)
		-- Properties on returned objects: .unixTimestamp, .unixTimestampMillis, .year, .month, .day, .hour, .minute, .second
		-- Methods on returned objects: :toIsoDate(), :formatUniversalTime(fmt), :formatLocalTime(fmt)
		DateTime = {
			now = function(): any
				return datetime.now()
			end,
			fromUnixTimestamp = function(ts: number): any
				return datetime.fromUnixTimestamp(ts)
			end,
			fromIsoDate = function(iso: string): any
				return datetime.fromIsoDate(iso)
			end,
			fromLocalTime = function(parts: any): any
				return datetime.fromLocalTime(parts)
			end,
			fromUniversalTime = function(parts: any): any
				return datetime.fromUniversalTime(parts)
			end,
		},

		-- Lune escape hatch — for test files that explicitly need Lune internals
		-- Usage: Lune.fs.readFile("path"), Lune.serde.encode("json", data), etc.
		Lune = {
			fs = fs,
			net = net,
			process = process,
			serde = serde,
			stdio = stdio,
			task = taskLib,
			datetime = datetime,
			regex = regex,
			luau = luau,
		},

		-- Error override prefixes the script name in messages
		error = function(msg: any, level: number?)
			error("[" .. scriptName .. "] " .. tostring(msg), (level or 1) + 1)
		end,
	}
end

-- ─── Script Runner ────────────────────────────────────────────────────────────

local function runScript(filePath: string)
	if not fs.isFile(filePath) then
		stdio.ewrite(
			stdio.color("red") .. "[runner] " .. stdio.color("reset") .. "File not found: " .. filePath .. "\n"
		)
		process.exit(1)
	end

	local source = fs.readFile(filePath)
	-- Extract just the filename (no extension) for display
	local scriptName = (string.match(filePath, "([^/\\]+)%.luau?$") or filePath)

	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset") .. "Running: " .. filePath .. "\n")

	local env = buildEnv(scriptName)

	-- Compile with custom environment
	-- injectGlobals = true merges Lune's built-in globals (math, string, table, …)
	-- into our env so scripts don't lose standard library access.
	local loadOk, loadResult = pcall(luau.load, source, {
		debugName = scriptName,
		environment = env,
		injectGlobals = true,
		codegenEnabled = false,
	})

	if not loadOk then
		stdio.ewrite(
			stdio.color("red")
				.. "[runner] compile error"
				.. stdio.color("reset")
				.. " in "
				.. filePath
				.. ":\n"
				.. tostring(loadResult)
				.. "\n"
		)
		process.exit(1)
	end

	local runOk, runErr = pcall(loadResult :: () -> ())
	if not runOk then
		stdio.ewrite(
			stdio.color("red")
				.. "[runner] runtime error"
				.. stdio.color("reset")
				.. " in "
				.. filePath
				.. ":\n"
				.. tostring(runErr)
				.. "\n"
		)
		process.exit(1)
	end

	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset") .. "Done.\n")
end

-- ─── Entry ────────────────────────────────────────────────────────────────────

local args = process.args

if #args == 0 then
	stdio.ewrite("Usage: lune run runner.luau <script.luau>\n")
	process.exit(1)
end

runScript(args[1])
