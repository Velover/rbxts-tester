--!strict
-- runner.luau (lute version)
-- Runs Luau scripts with Roblox-like globals and roblox-ts import support.
-- Always injects _G.test_env = true (this is a test runner).
--
-- Usage:
--   lute run runner.luau <script.luau>
--   lute run runner.luau --base-dir <compiled-out-dir> <script.luau>
--   lute run runner.luau --base-dir package/out package/out/tests/math.test.luau

local luau = require("@lute/luau")
local fs = require("@std/fs")
local process = require("@lute/process")
local json = require("@std/json")

local Inst = require("./integration/Instance")
local createGame = require("./integration/Game")
local DateTime = require("./integration/DateTime")
local Task = require("./integration/Task")

type Instance = Inst.Instance

-- ─── ANSI Colors ─────────────────────────────────────────────────────────────
local ANSI = {
	reset = "\27[0m",
	red = "\27[31m",
	green = "\27[32m",
	yellow = "\27[33m",
	cyan = "\27[36m",
	dim = "\27[2m",
}

-- ─── Logging ─────────────────────────────────────────────────────────────────
local function customPrint(...: any)
	local parts: { string } = {}
	for _, v in { ... } do
		table.insert(parts, tostring(v))
	end
	print(ANSI.cyan .. "[print]" .. ANSI.reset .. " " .. table.concat(parts, "\t"))
end

local function customWarn(...: any)
	local parts: { string } = {}
	for _, v in { ... } do
		table.insert(parts, tostring(v))
	end
	print(ANSI.yellow .. "[warn]" .. ANSI.reset .. " " .. table.concat(parts, "\t"))
end

local function log(tag: string, color: string, msg: string)
	print(color .. tag .. ANSI.reset .. " " .. msg)
end

-- ─── Module Cache & Shared State ─────────────────────────────────────────────
local moduleCache: { [any]: any } = {}
local sharedG: { [any]: any } = {}

-- Forward declarations
local buildEnv: (string, any?) -> { [string]: any }
local loadModuleScript: (any) -> any

-- ─── Create Game DataModel ────────────────────────────────────────────────────
local game = createGame()

-- ─── TS Runtime (Simplified for roblox-ts module resolution) ─────────────────
-- The compiled roblox-ts code does:
--   local TS = _G[script]
--   local mod = TS.import(script, parent, "child1", "child2")
-- We store TS in sharedG[scriptInstance] for each loaded script.
local TS = {}

function TS.import(context: any, module: any, ...: any): any
	local current = module
	local n = select("#", ...)
	for i = 1, n do
		current = (current :: any):WaitForChild(select(i, ...) :: string)
	end

	if moduleCache[current] then
		return moduleCache[current]
	end

	if not (current :: any)._filePath then
		error("TS.import: no file path for module " .. (current :: any).Name)
	end

	return loadModuleScript(current)
end

function TS.instanceof(obj: any, class: any): boolean
	if type(class) == "table" and type((class :: any).instanceof) == "function" then
		return (class :: any).instanceof(obj)
	end
	return false
end

TS.TRY_RETURN = 1
TS.TRY_BREAK = 2
TS.TRY_CONTINUE = 3

function TS.try(tryFn: () -> (), catchFn: ((any) -> ())?, finallyFn: (() -> ())?): (number?, any?)
	local ok, exitOrErr = pcall(tryFn)
	local exitType = if ok then exitOrErr else nil
	local tryErr = if ok then nil else exitOrErr

	local catchOk = true
	local catchErr: any = nil
	if not ok and catchFn then
		catchOk, catchErr = pcall(catchFn, tryErr)
	end

	if finallyFn then
		finallyFn()
	end

	if not catchOk then
		error(catchErr, 2)
	end
	if not ok and not catchFn then
		error(tryErr, 2)
	end

	return exitType
end

-- ─── Custom require ──────────────────────────────────────────────────────────
function loadModuleScript(moduleScript: any): any
	if moduleCache[moduleScript] then
		return moduleCache[moduleScript]
	end

	local filePath = (moduleScript :: any)._filePath
	if not filePath then
		error("Cannot require: no file path for " .. (moduleScript :: any).Name)
	end

	local source = fs.readFileToString(filePath :: string)

	-- Store TS in _G for this script (roblox-ts does: local TS = _G[script])
	sharedG[moduleScript] = TS

	-- Build environment with all globals
	local env = buildEnv((moduleScript :: any).Name, moduleScript)

	-- Compile and load
	local bc = luau.compile(source)
	local fn = luau.load(bc, "@" .. (moduleScript :: any).Name, env)

	local result = fn()

	moduleCache[moduleScript] = result
	return result
end

local function customRequire(pathOrModule: any): any
	if type(pathOrModule) == "table" then
		-- ModuleScript require (roblox-ts pattern)
		return loadModuleScript(pathOrModule)
	elseif type(pathOrModule) == "string" then
		-- String path — try native lute require first
		local ok, result = pcall(require, pathOrModule)
		if ok then
			return result
		end
		-- Fallback: load as a file
		local filePath = pathOrModule :: string
		if not fs.exists(filePath) then
			if fs.exists(filePath .. ".luau") then
				filePath = filePath .. ".luau"
			elseif fs.exists(filePath .. ".lua") then
				filePath = filePath .. ".lua"
			else
				error("Module not found: " .. tostring(pathOrModule))
			end
		end

		if moduleCache[filePath] then
			return moduleCache[filePath]
		end

		local source = fs.readFileToString(filePath)
		local env = buildEnv(filePath, nil)
		local bc = luau.compile(source)
		local fn = luau.load(bc, "@" .. filePath, env)
		local result = fn()
		moduleCache[filePath] = result
		return result
	else
		error("Invalid argument to require: " .. tostring(pathOrModule))
	end
end

-- ─── Environment Builder ─────────────────────────────────────────────────────
-- Builds the global environment table for a loaded script.
-- Must include ALL standard Luau globals since luau.load with custom env
-- replaces the entire global scope.
function buildEnv(scriptName: string, scriptInstance: any): { [string]: any }
	return {
		-- ── Standard Luau globals ──────────────────────────────────────────
		math = math,
		string = string,
		table = table,
		coroutine = coroutine,
		os = os,
		debug = debug,
		bit32 = bit32,
		utf8 = utf8,
		buffer = buffer,

		type = type,
		typeof = typeof,
		assert = assert,
		error = error,
		pcall = pcall,
		xpcall = xpcall,
		require = customRequire,
		print = customPrint,
		warn = customWarn,
		tostring = tostring,
		tonumber = tonumber,
		select = select,
		ipairs = ipairs,
		pairs = pairs,
		next = next,
		rawget = rawget,
		rawset = rawset,
		rawequal = rawequal,
		rawlen = rawlen,
		setmetatable = setmetatable,
		getmetatable = getmetatable,
		unpack = unpack,
		newproxy = newproxy,
		collectgarbage = collectgarbage,
		gcinfo = gcinfo,

		-- ── Roblox globals ─────────────────────────────────────────────────
		game = game,
		workspace = game._children["Workspace"],
		script = scriptInstance or Inst.makeInstance(scriptName, "Script", nil),
		_G = sharedG,

		-- ── Task library ───────────────────────────────────────────────────
		task = Task.table,

		-- Bare task shims (Roblox top-level compatibility)
		wait = Task.wait,
		spawn = Task.spawn,
		delay = Task.delay,

		-- ── DateTime ───────────────────────────────────────────────────────
		DateTime = DateTime,

		-- ── tick ───────────────────────────────────────────────────────────
		tick = function(): number
			return os.clock()
		end,

		-- ── Lune escape hatch (mapped to lute equivalents) ─────────────────
		Lune = {
			fs = fs,
			process = process,
			task = taskLib,
			net = net,
			serde = {
				encode = function(_format: string, value: any): string
					return json.serialize(value)
				end,
				decode = function(_format: string, str: string): any
					return json.deserialize(str)
				end,
			},
		},
	}
end

-- ─── Script Runner ────────────────────────────────────────────────────────────
local function runScript(filePath: string, baseDir: string?)
	if not fs.exists(filePath) or fs.type(filePath) ~= "file" then
		print(ANSI.red .. "[runner]" .. ANSI.reset .. " File not found: " .. filePath)
		process.exit(1)
	end

	-- Always enable test mode — this is a test runner
	sharedG.test_env = true

	-- Build Instance tree from base directory (for roblox-ts module resolution)
	local rootFolder: Instance? = nil
	if baseDir and fs.exists(baseDir) and fs.type(baseDir) == "dir" then
		rootFolder = Inst.makeInstance(baseDir, "Folder", nil)
		Inst.buildInstanceTree(rootFolder, baseDir)

		-- Map into ReplicatedStorage/TS for TS.import resolution
		local repStorage = game:GetService("ReplicatedStorage")
		repStorage._children["TS"] = rootFolder

		-- Map include directory (sibling of baseDir)
		local parentDir = baseDir:match("^(.+)[/\\]") or "."
		local includeDir = parentDir .. "/include"
		if fs.exists(includeDir) and fs.type(includeDir) == "dir" then
			local includeFolder = Inst.addChild(repStorage, "rbxts_include", "Folder")
			Inst.buildInstanceTree(includeFolder, includeDir)
		end

		log("[runner]", ANSI.dim, "Built Instance tree from: " .. baseDir)
	end

	-- Create script instance for entry point.
	-- If we have a tree, find the matching ModuleScript so script.Parent navigates correctly.
	local scriptName = filePath:match("([^/\\]+)%.luau?$") or filePath
	local scriptInstance: any
	if rootFolder then
		-- Normalize path: use forward slashes for matching
		local normalizedPath = filePath:gsub("\\", "/")
		local found = Inst.findByFilePath(rootFolder, normalizedPath)
		if found then
			scriptInstance = found
		end
	end
	if not scriptInstance then
		scriptInstance = Inst.makeInstance(scriptName, "Script", game:GetService("ServerScriptService"))
	end

	log("[runner]", ANSI.green, "Running: " .. filePath)

	-- Store TS in _G for the entry script
	sharedG[scriptInstance] = TS

	local source = fs.readFileToString(filePath)
	local env = buildEnv(scriptName, scriptInstance)

	local compileOk, bytecodeOrErr = pcall(luau.compile, source)
	if not compileOk then
		print(ANSI.red .. "[runner] compile error" .. ANSI.reset .. ":\n" .. tostring(bytecodeOrErr))
		process.exit(1)
	end

	local loadOk, fnOrErr = pcall(luau.load, bytecodeOrErr :: any, "@" .. scriptName, env)
	if not loadOk then
		print(ANSI.red .. "[runner] load error" .. ANSI.reset .. ":\n" .. tostring(fnOrErr))
		process.exit(1)
	end

	local runOk, runErr = pcall(fnOrErr :: () -> ())
	if not runOk then
		print(ANSI.red .. "[runner] runtime error" .. ANSI.reset .. ":\n" .. tostring(runErr))
		process.exit(1)
	end

	log("[runner]", ANSI.green, "Done.")
end

-- ─── Entry ────────────────────────────────────────────────────────────────────
local args = process.args

if #args == 0 then
	print("Usage: lute run runner.luau [--base-dir <dir>] <script.luau>")
	print("")
	print("Always injects _G.test_env = true for test frameworks.")
	print("")
	print("Options:")
	print("  --base-dir <dir>    Base dir for Instance tree (roblox-ts compiled output)")
	print("")
	print("Examples:")
	print("  lute run runner.luau scripts/hello.luau")
	print("  lute run runner.luau --base-dir package/out package/out/tests/math.test.luau")
	process.exit(0)
end

local baseDir: string? = nil
local scriptPath = ""

local i = 1
while i <= #args do
	local arg = args[i]
	if arg == "--base-dir" then
		i += 1
		if i <= #args then
			baseDir = args[i]
		else
			print(ANSI.red .. "[runner]" .. ANSI.reset .. " --base-dir requires a value")
			process.exit(1)
		end
	elseif arg:sub(1, 2) == "--" then
		print(ANSI.red .. "[runner]" .. ANSI.reset .. " Unknown option: " .. arg)
		process.exit(1)
	else
		scriptPath = arg
	end
	i += 1
end

if scriptPath == "" then
	print(ANSI.red .. "[runner]" .. ANSI.reset .. " No script path provided")
	process.exit(1)
end

runScript(scriptPath, baseDir)
