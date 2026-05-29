--!strict
-- runner_lute.luau
-- Runs a Luau script file with Roblox-like globals using the **lute** runtime.
-- Supports roblox-ts compiled output with TS.import / _G[script] pattern.
--
-- Usage:
--   lute run runner/runner_lute.luau <path/to/script.luau> [--no-test-env]
--
-- Examples:
--   lute run runner/runner_lute.luau runner/scripts/hello.luau
--   lute run runner/runner_lute.luau package/out/tests/math.test.luau
--   lute run runner/runner_lute.luau my_script.luau --no-test-env
--
-- Flags:
--   --no-test-env   Do NOT inject _G.test_env = true (run in "production" mode)

local luau = require("@lute/luau")
local fs = require("@lute/fs")
local process = require("@lute/process")
local net = require("@lute/net")

-- ─── Global warn mock (lute has no built-in warn) ────────────────────────────

local function warnFn(...: any)
	local parts: { string } = {}
	for _, v in { ... } do
		table.insert(parts, tostring(v))
	end
	print("[warn] " .. table.concat(parts, "\t"))
end

-- ─── Constants ───────────────────────────────────────────────────────────────

local INTEGRATION_DIR = "runner/integration"
local INCLUDE_DIR = "game/include"
local RUNTIME_LIB_FILE = INCLUDE_DIR .. "/RuntimeLib.lua"
local PROMISE_FILE = INCLUDE_DIR .. "/Promise.lua"

-- ─── Utility helpers ─────────────────────────────────────────────────────────

local function readFile(path: string): string
	local f = fs.open(path, "r")
	local data = fs.read(f)
	fs.close(f)
	return data
end

local function pathDir(p: string): string
	return (string.match(p, "^(.-)[/\\][^/\\]*$")) or "."
end

local function pathBase(p: string): string
	return (string.match(p, "([^/\\]+)$")) or p
end

local function stripExt(p: string): string
	return (string.match(p, "^(.+)%.%w+$")) or p
end

local function pathJoin(a: string, b: string): string
	if a == "." or a == "" then
		return b
	end
	return a .. "/" .. b
end

-- ─── Integration module loader ───────────────────────────────────────────────
-- Loads a .luau file from integration/ by compiling and executing it.
-- No custom env → lute auto-injects all builtins.

local function loadIntegration(name: string): any
	local path = INTEGRATION_DIR .. "/" .. name .. ".luau"
	local src = readFile(path)
	local bc = luau.compile(src)
	local fn = luau.load(bc, "@" .. path)
	return fn()
end

-- ─── Load integration modules ────────────────────────────────────────────────

local RunService = loadIntegration("run_service")
local HttpService = loadIntegration("http_service")
HttpService.init({ net = net })
local taskLib = loadIntegration("task_library")
taskLib.init({ task = require("@lute/task") })
local game = loadIntegration("game_datamodel").init({
	HttpService = HttpService,
	RunService = RunService,
})

-- ─── Module cache (loaded once, then re-used) ────────────────────────────────

local moduleCache: { [string]: any } = {}

-- ─── Instance system ─────────────────────────────────────────────────────────
-- Lightweight mock of Roblox Instance tree, backed by the filesystem.
-- Each Instance knows its filesystem path and can resolve children lazily.

type Instance = {
	Name: string,
	ClassName: string,
	Parent: Instance?,
	WaitForChild: (self: Instance, childName: string, timeout: number?) -> Instance,
	FindFirstChild: (self: Instance, childName: string) -> Instance?,
	GetFullName: (self: Instance) -> string,
	GetChildren: (self: Instance) -> { Instance },
	IsA: (self: Instance, className: string) -> boolean,
	-- internal
	__path: string,
	__children: { [string]: Instance },
}

local instanceCache: { [string]: Instance } = {}

-- Forward-declare getOrCreate so the WaitForChild closure can reference it
local getOrCreate: (className: string, name: string, parent: Instance?, fspath: string) -> Instance

local function makeInstance(className: string, name: string, parent: Instance?, fspath: string): Instance
	local inst: any = {
		Name = name,
		ClassName = className,
		Parent = parent,
		__path = fspath,
		__children = {},
	}

	inst.WaitForChild = function(self: any, childName: string, _timeout: number?): Instance
		local child = self.__children[childName]
		if child then
			return child
		end

		local base = pathJoin(self.__path, childName)
		if fs.exists(base .. ".luau") then
			child = getOrCreate("ModuleScript", childName, self, base .. ".luau")
		elseif fs.exists(base .. ".lua") then
			child = getOrCreate("ModuleScript", childName, self, base .. ".lua")
		elseif fs.exists(base) then
			child = getOrCreate("Folder", childName, self, base)
		end

		if not child then
			error("WaitForChild: '" .. childName .. "' not found under " .. self:GetFullName())
		end
		self.__children[childName] = child
		return child
	end

	inst.FindFirstChild = function(self: any, childName: string): Instance?
		return self.__children[childName]
	end

	inst.GetFullName = function(self: any): string
		local parts = {}
		local cur: Instance? = self
		while cur do
			table.insert(parts, 1, cur.Name)
			cur = cur.Parent
		end
		return table.concat(parts, ".")
	end

	inst.GetChildren = function(self: any): { Instance }
		local out = {}
		for _, c in self.__children do
			table.insert(out, c)
		end
		return out
	end

	inst.IsA = function(self: any, cn: string): boolean
		return self.ClassName == cn
	end

	-- Metatable so `inst.Foo` falls through to __children.
	-- Critical for roblox-ts: require(script.Parent.Promise)
	setmetatable(inst, {
		__index = function(_self: any, key: string): any
			local raw = rawget(inst, key)
			if raw ~= nil then
				return raw
			end
			return inst.__children[key]
		end,
		__tostring = function(): string
			return name
		end,
	})

	return inst :: Instance
end

getOrCreate = function(className: string, name: string, parent: Instance?, fspath: string): Instance
	if instanceCache[fspath] then
		local cached = instanceCache[fspath]
		if parent then
			cached.Parent = parent
		end
		return cached
	end
	local inst = makeInstance(className, name, parent, fspath)
	instanceCache[fspath] = inst
	if parent then
		parent.__children[name] = inst
	end
	return inst
end

local function buildTree(dirPath: string, parent: Instance?): Instance
	local dirName = pathBase(dirPath)
	local root = getOrCreate("Folder", dirName, parent, dirPath)

	local ok, entries = pcall(fs.listdir, dirPath)
	if not ok then
		return root
	end

	for _, entry in entries do
		local full = pathJoin(dirPath, entry.name)
		if entry.type == "file" and string.match(entry.name, "%.luau?$") then
			local modName = stripExt(entry.name)
			getOrCreate("ModuleScript", modName, root, full)
		elseif entry.type == "dir" and entry.name ~= "node_modules" then
			buildTree(full, root)
		end
	end

	return root
end

local function resolveScript(filePath: string): (Instance, Instance)
	local absDir = pathDir(filePath)
	local baseName = stripExt(pathBase(filePath))

	local grandparent = pathDir(absDir)
	local root: Instance
	if grandparent ~= "." and grandparent ~= absDir then
		root = buildTree(grandparent, nil)
	else
		root = buildTree(absDir, nil)
	end

	local dirInst: Instance = root
	if root.__path ~= absDir then
		local rel = string.sub(absDir, #root.__path + 2)
		for part in string.gmatch(rel, "([^/]+)") do
			dirInst = dirInst:WaitForChild(part)
		end
	end

	local scriptInst = dirInst.__children[baseName]
	if not scriptInst then
		scriptInst = getOrCreate("ModuleScript", baseName, dirInst, filePath)
		dirInst.__children[baseName] = scriptInst
	end

	return scriptInst, root
end

-- ─── Shared _G ───────────────────────────────────────────────────────────────

local sharedG: { [any]: any } = {}

-- ─── Custom require ──────────────────────────────────────────────────────────

local getModuleEnv: () -> { [any]: any }

local nativeRequire = require :: any

local function customRequire(pathOrInst: any): any
	if type(pathOrInst) == "table" and pathOrInst.__path then
		local p = pathOrInst.__path :: string
		if moduleCache[p] then
			return moduleCache[p]
		end

		local src = readFile(p)
		local bc = luau.compile(src)
		local menv = getModuleEnv()
		local loadOk, fnOrErr = pcall(luau.load, bc, p, menv)
		if not loadOk then
			error("Failed to load module " .. p .. ": " .. tostring(fnOrErr), 2)
		end
		local fn = fnOrErr :: () -> ()
		local ok, result = pcall(fn)
		if not ok then
			error("Error in module " .. p .. ": " .. tostring(result), 2)
		end
		moduleCache[p] = result
		return result
	end

	return nativeRequire(pathOrInst)
end

-- ─── Module env (builtins + shared _G) ───────────────────────────────────────

do
	local cachedEnv: { [any]: any } = nil
	getModuleEnv = function(): { [any]: any }
		if cachedEnv then
			return cachedEnv
		end
		cachedEnv = {
			_G = sharedG,
			require = customRequire,
			print = print,
			warn = warnFn,
			error = error,
			pcall = pcall,
			xpcall = xpcall,
			type = type,
			typeof = typeof,
			pairs = pairs,
			ipairs = ipairs,
			next = next,
			select = select,
			unpack = unpack or table.unpack,
			setmetatable = setmetatable,
			getmetatable = getmetatable,
			rawget = rawget,
			rawset = rawset,
			rawequal = rawequal,
			rawlen = rawlen,
			assert = assert,
			tonumber = tonumber,
			tostring = tostring,
			math = math,
			string = string,
			table = table,
			os = os,
			coroutine = coroutine,
			debug = debug,
			bit32 = bit32,
			buffer = buffer,
			utf8 = utf8,
			gcinfo = gcinfo,
			collectgarbage = collectgarbage,
			newproxy = newproxy,
		}
		return cachedEnv
	end
end

-- ─── RuntimeLib loader ───────────────────────────────────────────────────────

local TS: any = nil

local function loadRuntimeLib(): any?
	if not fs.exists(RUNTIME_LIB_FILE) then
		return nil
	end

	local includeInst = getOrCreate("Folder", "rbxts_include", nil, INCLUDE_DIR)
	local promiseInst = getOrCreate("ModuleScript", "Promise", includeInst, PROMISE_FILE)
	local rtLibInst = getOrCreate("ModuleScript", "RuntimeLib", includeInst, RUNTIME_LIB_FILE)

	local mockRS = {
		Name = "ReplicatedStorage",
		ClassName = "ReplicatedStorage",
		WaitForChild = function(_self: any, childName: string): any
			if childName == "rbxts_include" then
				return includeInst
			end
			error("WaitForChild: '" .. childName .. "' not found")
		end,
	}

	local mockGame = {
		Name = "Game",
		ClassName = "DataModel",
		ReplicatedStorage = mockRS,
		Workspace = { Name = "Workspace", ClassName = "Workspace" },
		RunService = RunService,
		GetService = function(_self: any, serviceName: string): any
			if serviceName == "RunService" then
				return RunService
			end
			if serviceName == "ReplicatedStorage" then
				return mockRS
			end
			return { Name = serviceName, ClassName = serviceName }
		end,
		FindService = function(_self: any, serviceName: string): any?
			if serviceName == "RunService" then
				return RunService
			end
			if serviceName == "ReplicatedStorage" then
				return mockRS
			end
			return nil
		end,
		IsLoaded = function(): boolean
			return true
		end,
	}

	local roblEnv: { [any]: any } = {
		game = mockGame,
		script = nil :: any,
		_G = sharedG,
		require = customRequire,
		print = print,
		warn = warnFn,
		error = error,
		pcall = pcall,
		xpcall = xpcall,
		type = type,
		typeof = typeof,
		pairs = pairs,
		ipairs = ipairs,
		next = next,
		select = select,
		unpack = unpack or table.unpack,
		setmetatable = setmetatable,
		getmetatable = getmetatable,
		rawget = rawget,
		rawset = rawset,
		rawequal = rawequal,
		rawlen = rawlen,
		assert = assert,
		tonumber = tonumber,
		tostring = tostring,
		math = math,
		string = string,
		table = table,
		os = os,
		coroutine = coroutine,
		debug = debug,
		bit32 = bit32,
		buffer = buffer,
		utf8 = utf8,
		gcinfo = gcinfo,
		collectgarbage = collectgarbage,
		newproxy = newproxy,
	}

	-- Pre-load Promise.lua
	if fs.exists(PROMISE_FILE) then
		roblEnv.script = promiseInst
		local pSrc = readFile(PROMISE_FILE)
		local pBc = luau.compile(pSrc)
		local pFn = luau.load(pBc, "@" .. PROMISE_FILE, roblEnv)
		moduleCache[PROMISE_FILE] = pFn()
	end

	-- Load RuntimeLib.lua
	roblEnv.script = rtLibInst
	local src = readFile(RUNTIME_LIB_FILE)
	local bc = luau.compile(src)
	local fn = luau.load(bc, "@" .. RUNTIME_LIB_FILE, roblEnv)
	TS = fn()
	return TS
end

-- ─── Environment builder ─────────────────────────────────────────────────────

local function buildEnv(scriptName: string, scriptInst: Instance, injectTestEnv: boolean): { [any]: any }
	if injectTestEnv then
		sharedG["test_env"] = true
	end

	return {
		game = game,
		workspace = game.Workspace,
		script = scriptInst,
		_G = sharedG,

		print = print,
		warn = warnFn,
		require = customRequire,

		tick = taskLib.tick,

		task = {
			wait = taskLib.taskWait,
			spawn = taskLib.taskSpawn,
			delay = taskLib.taskDelay,
			defer = taskLib.taskDefer,
			cancel = taskLib.taskCancel,
		},

		wait = taskLib.wait,
		spawn = taskLib.spawn,
		delay = taskLib.delay,

		DateTime = {
			now = taskLib.dateTimeNow,
			fromUnixTimestamp = taskLib.dateTimeFromUnix,
		},

		math = math,
		string = string,
		table = table,
		os = os,
		coroutine = coroutine,
		debug = debug,
		bit32 = bit32,
		buffer = buffer,
		utf8 = utf8,
		error = function(msg: any, level: number?)
			error("[" .. scriptName .. "] " .. tostring(msg), (level or 1) + 1)
		end,
		pcall = pcall,
		xpcall = xpcall,
		type = type,
		typeof = typeof,
		pairs = pairs,
		ipairs = ipairs,
		next = next,
		select = select,
		unpack = unpack or table.unpack,
		setmetatable = setmetatable,
		getmetatable = getmetatable,
		rawget = rawget,
		rawset = rawset,
		rawequal = rawequal,
		rawlen = rawlen,
		assert = assert,
		tonumber = tonumber,
		tostring = tostring,
		gcinfo = gcinfo,
		collectgarbage = collectgarbage,
		newproxy = newproxy,
	}
end

-- ─── Script runner ───────────────────────────────────────────────────────────

local function runScript(filePath: string, injectTestEnv: boolean)
	if not fs.exists(filePath) then
		print("[runner] File not found: " .. filePath)
		process.exit(1)
	end

	local source = readFile(filePath)
	local scriptName = stripExt(pathBase(filePath))

	print("[runner] Running: " .. filePath)

	TS = loadRuntimeLib()
	if TS then
		print("[runner] RuntimeLib loaded ✓")
	else
		print("[runner] No RuntimeLib found — running without roblox-ts runtime")
	end

	local scriptInst, _rootInst = resolveScript(filePath)

	if TS then
		sharedG[scriptInst] = TS
	end

	local env = buildEnv(scriptName, scriptInst, injectTestEnv)

	local bc = luau.compile(source)
	local fn = luau.load(bc, "@" .. filePath, env)

	local ok, err = pcall(fn)
	if not ok then
		print("[runner] Runtime error in " .. filePath .. ":\n" .. tostring(err))
		process.exit(1)
	end

	print("[runner] Done.")
end

-- ─── Entry point ─────────────────────────────────────────────────────────────

local args = process.args
local injectTestEnv = true
local scriptPath: string? = nil

-- process.args[1] is the runner script itself; user args start at index 2
for i = 2, #args do
	local arg = args[i]
	if arg == "--no-test-env" then
		injectTestEnv = false
	else
		scriptPath = arg
	end
end

if not scriptPath then
	print("Usage: lute run runner/runner_lute.luau <script.luau> [--no-test-env]")
	print("")
	print("Runs a Luau script with Roblox-like globals using the lute runtime.")
	print("Supports roblox-ts compiled output with TS.import / _G[script].")
	print("")
	print("Arguments:")
	print("  <script.luau>       Path to the script to run")
	print("")
	print("Flags:")
	print("  --no-test-env       Do NOT inject _G.test_env = true (run in")
	print("                      'production' mode; test functions will be")
	print("                      skipped)")
	print("")
	print("Examples:")
	print("  lute run runner/runner_lute.luau runner/scripts/hello.luau")
	print("  lute run runner/runner_lute.luau package/out/tests/math.test.luau")
	print("  lute run runner/runner_lute.luau my_script.luau --no-test-env")
	process.exit(1)
end

runScript(scriptPath :: string, injectTestEnv)
