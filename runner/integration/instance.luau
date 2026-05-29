--!strict
-- integration/instance.luau
-- Virtual Instance tree for running roblox-ts compiled Luau outside Roblox.
-- Provides: Instance, Folder, ModuleScript, DataModel (game), and a custom
-- require() that loads ModuleScripts from disk via @lune/luau.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local stdio = require("@lune/stdio")

-- ═══════════════════════════════════════════════════════════════════════════
-- Instance
-- ═══════════════════════════════════════════════════════════════════════════

export type Instance = {
	Name: string,
	ClassName: string,
	Parent: Instance?,
	_children: { Instance },
	_source: string?, -- file path for ModuleScripts
	_cached: any?, -- cached require result
	_env: { [string]: any }?, -- per-module environment override
}

local Instance = {}
Instance.__index = Instance

function Instance.new(className: string, name: string): Instance
	return setmetatable({
		ClassName = className,
		Name = name,
		Parent = nil :: Instance?,
		_children = {} :: { Instance },
		_source = nil :: string?,
		_cached = nil :: any,
		_env = nil,
	}, Instance) :: any
end

function Instance:AddChild(child: Instance)
	table.insert(self._children, child)
	child.Parent = self
end

function Instance:FindFirstChild(name: string): Instance?
	for _, child in self._children do
		if child.Name == name then
			return child
		end
	end
	return nil
end

function Instance:WaitForChild(name: string): Instance
	-- Synchronous in our context — just FindFirstChild with a clear error
	local child = self:FindFirstChild(name)
	if child then
		return child
	end
	error(string.format("WaitForChild: '%s' is not a valid member of %s '%s'", name, self.ClassName, self.Name), 2)
end

function Instance:GetFullName(): string
	local parts: { string } = { self.Name }
	local obj = self.Parent
	while obj do
		table.insert(parts, 1, obj.Name)
		obj = obj.Parent
	end
	return table.concat(parts, ".")
end

function Instance:IsA(className: string): boolean
	return self.ClassName == className
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Tree builder — scans a directory and creates a virtual Instance tree
-- ═══════════════════════════════════════════════════════════════════════════

local function buildTree(dirPath: string, name: string?): Instance
	local rootName = name or "Root"
	local folder = Instance.new("Folder", rootName)

	if not fs.isDir(dirPath) then
		return folder
	end

	local entries = fs.readDir(dirPath)
	table.sort(entries) -- deterministic order

	for _, entry in entries do
		local fullPath = dirPath .. "/" .. entry
		if fs.isDir(fullPath) then
			-- Strip trailing / from entry name if present
			local dirName = entry:gsub("/$", "")
			local child = buildTree(fullPath, dirName)
			folder:AddChild(child)
		elseif entry:match("%.luau$") then
			-- ModuleScript — name is filename without extension
			local moduleName = entry:gsub("%.luau$", "")
			local mod = Instance.new("ModuleScript", moduleName)
			mod._source = fullPath
			folder:AddChild(mod)
		end
	end

	return folder
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Module require system
-- ═══════════════════════════════════════════════════════════════════════════

-- Shared state for the runtime
local moduleCache: { [Instance]: any } = {}
local sharedG: { [string]: any } = {}

-- Forward declarations
local TS: { [string]: any }
local buildModuleEnv: (Instance) -> { [string]: any }

-- Custom require that handles ModuleScript instances
local function customRequire(target: any): any
	-- If it's a string, fall back to Lune's native require (for @lune/* etc.)
	if type(target) == "string" then
		return require(target) :: any
	end

	-- It's a ModuleScript instance
	local inst = target :: Instance

	-- Return cached result if available
	if moduleCache[inst] ~= nil then
		return moduleCache[inst]
	end

	if not inst._source then
		error("Cannot require ModuleScript '" .. inst.Name .. "': no source file", 2)
	end

	if not fs.isFile(inst._source :: string) then
		error("Cannot require ModuleScript '" .. inst.Name .. "': file not found: " .. (inst._source :: string), 2)
	end

	local source = fs.readFile(inst._source :: string)

	-- Register TS in _G for this script (roblox-ts convention)
	if not sharedG[inst] then
		sharedG[inst] = TS
	end

	local env = buildModuleEnv(inst)

	local loadOk, loadResult = pcall(luau.load, source, inst.Name)
	if not loadOk then
		error(string.format("[require] compile error in '%s':\n%s", inst:GetFullName(), tostring(loadResult)), 2)
	end

	-- Inject environment via setfenv
	setfenv(loadResult :: any, setmetatable(env, { __index = getfenv(0) }))

	local runOk, runResult = pcall(loadResult :: () -> ())
	if not runOk then
		error(string.format("[require] runtime error in '%s':\n%s", inst:GetFullName(), tostring(runResult)), 2)
	end

	-- ModuleScripts return their value (or {} if they return nothing)
	local result = if runResult ~= nil then runResult else {}
	moduleCache[inst] = result
	return result
end

-- ═══════════════════════════════════════════════════════════════════════════
-- TS runtime — mirrors roblox-ts RuntimeLib.lua
-- ═══════════════════════════════════════════════════════════════════════════

local currentlyLoading: { [Instance]: Instance? } = {}
local registeredLibraries: { [Instance]: boolean } = {}

TS = {
	Promise = nil, -- set externally if Promise.lua is available

	import = function(context: Instance, module: Instance, ...: string): any
		-- Navigate the instance tree: module:WaitForChild(arg1):WaitForChild(arg2)...
		for i = 1, select("#", ...) do
			local childName = select(i, ...)
			module = module:WaitForChild(childName)
		end

		if module.ClassName ~= "ModuleScript" then
			error(
				string.format(
					"Failed to import! Expected ModuleScript, got %s (%s)",
					module.ClassName,
					module:GetFullName()
				),
				2
			)
		end

		currentlyLoading[context] = module

		-- Circular dependency detection
		local currentModule: Instance? = module
		local depth = 0
		while currentModule do
			depth += 1
			currentModule = currentlyLoading[currentModule]
			if currentModule == module then
				local str = module.Name
				local walk: Instance? = module
				for _ = 1, depth do
					walk = currentlyLoading[walk]
					if walk then
						str = str .. "  ⇒ " .. walk.Name
					end
				end
				error("Failed to import! Detected a circular dependency chain: " .. str, 2)
			end
		end

		-- Register TS for this module
		if not registeredLibraries[module] then
			if sharedG[module] then
				error("Invalid module access! Do you have multiple TS runtimes? " .. module:GetFullName(), 2)
			end
			sharedG[module] = TS
			registeredLibraries[module] = true
		end

		local data = customRequire(module)

		if currentlyLoading[context] == module then
			currentlyLoading[context] = nil
		end

		return data
	end,

	getModule = function(context: Instance, scope: string, moduleName: string): Instance
		local object: Instance? = context
		while object do
			local nodeModules = object:FindFirstChild("node_modules")
			if nodeModules then
				local scopeFolder = nodeModules:FindFirstChild(scope)
				if scopeFolder then
					local mod = scopeFolder:FindFirstChild(moduleName)
					if mod then
						return mod
					end
				end
			end
			object = object.Parent
		end
		error("roblox-ts: Could not find module: " .. moduleName, 2)
	end,

	instanceof = function(obj: any, class: any): boolean
		if type(class) == "table" and type(class.instanceof) == "function" then
			return class.instanceof(obj)
		end
		if type(obj) == "table" then
			local mt = getmetatable(obj)
			while mt ~= nil do
				if mt == class then
					return true
				end
				local inner = getmetatable(mt)
				if inner then
					mt = if type(inner) == "table" and rawget(inner, "__index") then inner.__index else nil
				else
					mt = nil
				end
			end
		end
		return false
	end,

	async = function(callback: (...any) -> ...any)
		return function(...: any)
			local n = select("#", ...)
			local args = { ... }
			-- Simple sync wrapper — Promises not fully supported in Lune runner
			local ok, result = pcall(callback, unpack(args, 1, n))
			if ok then
				return result
			else
				error(result, 2)
			end
		end
	end,
}

-- ═══════════════════════════════════════════════════════════════════════════
-- Module environment builder
-- ═══════════════════════════════════════════════════════════════════════════

-- We pass a minimal environment; injectGlobals = true adds math, string, table, etc.
buildModuleEnv = function(scriptInst: Instance): { [string]: any }
	return {
		script = scriptInst,
		_G = sharedG,
		require = customRequire,
	}
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Public API
-- ═══════════════════════════════════════════════════════════════════════════

return {
	Instance = Instance,
	buildTree = buildTree,
	customRequire = customRequire,
	sharedG = sharedG,
	moduleCache = moduleCache,
	TS = TS,
	resetCache = function()
		for k in moduleCache do
			moduleCache[k] = nil
		end
		for k in registeredLibraries do
			registeredLibraries[k] = nil
		end
		for k in currentlyLoading do
			currentlyLoading[k] = nil
		end
		-- Clear ModuleScript keys from sharedG (they're table keys, not string keys)
		for k in sharedG do
			if type(k) ~= "string" then
				sharedG[k] = nil
			end
		end
	end,
}
