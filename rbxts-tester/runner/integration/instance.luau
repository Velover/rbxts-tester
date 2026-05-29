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

-- Parent stored outside raw table so __newindex always fires
local parents: { [Instance]: Instance? } = {}

-- __index: first check class methods, then fall back to FindFirstChild (Roblox behavior)
Instance.__index = function(self: Instance, key: string): any
	-- Check class methods first
	local method = rawget(Instance, key)
	if method ~= nil then
		return method
	end
	-- Check Parent (stored externally)
	if key == "Parent" then
		return parents[self]
	end
	-- Fall back to child lookup (Roblox: instance.Name resolves children)
	if type(key) == "string" then
		return self:FindFirstChild(key)
	end
	return nil
end

-- __newindex: handle Parent reparenting (move child from old parent to new parent)
Instance.__newindex = function(self: Instance, key: string, value: any)
	if key == "Parent" then
		local oldParent = parents[self]
		-- Remove from old parent's children
		if oldParent and type(oldParent) == "table" and oldParent._children then
			local children = oldParent._children
			for i = #children, 1, -1 do
				if children[i] == self then
					table.remove(children, i)
					break
				end
			end
		end
		-- Store in external table
		parents[self] = value
		-- Add to new parent's children (avoid duplicates)
		if value and type(value) == "table" and value._children then
			local children = value._children
			local alreadyChild = false
			for _, child in children do
				if child == self then
					alreadyChild = true
					break
				end
			end
			if not alreadyChild then
				table.insert(children, self)
			end
		end
	else
		rawset(self, key, value)
	end
end

function Instance.new(className: string, name: string): Instance
	local inst = setmetatable({
		ClassName = className,
		Name = name,
		_children = {} :: { Instance },
		_source = nil :: string?,
		_cached = nil :: any,
		_env = nil,
	}, Instance) :: any
	parents[inst] = nil
	return inst
end

function Instance:AddChild(child: Instance)
	table.insert(self._children, child)
	parents[child] = self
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

function Instance:GetChildren(): { Instance }
	return self._children
end

function Instance:RemoveChild(child: Instance)
	local children = self._children
	for i = #children, 1, -1 do
		if children[i] == child then
			table.remove(children, i)
			parents[child] = nil
			return
		end
	end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Tree builder — scans a directory and creates a virtual Instance tree
-- ═══════════════════════════════════════════════════════════════════════════

local function buildTree(dirPath: string, name: string?): Instance
	local rootName = name or "Root"

	if not fs.isDir(dirPath) then
		return Instance.new("Folder", rootName)
	end

	local folder = Instance.new("Folder", rootName)

	local entries = fs.readDir(dirPath)
	table.sort(entries) -- deterministic order

	for _, entry in entries do
		local fullPath = dirPath .. "/" .. entry
		if fs.isDir(fullPath) then
			-- Strip trailing / from entry name if present
			local dirName = entry:gsub("/$", "")
			-- Check for init.lua/init.luau — if present, the directory IS a ModuleScript
			local initFile = nil
			if fs.isFile(fullPath .. "/init.luau") then
				initFile = fullPath .. "/init.luau"
			elseif fs.isFile(fullPath .. "/init.lua") then
				initFile = fullPath .. "/init.lua"
			end
			if initFile then
				local mod = Instance.new("ModuleScript", dirName)
				mod._source = initFile
				-- Also add sibling .lua/.luau files as child ModuleScripts
				for _, childEntry in fs.readDir(fullPath) do
					if childEntry:match("%.luau?$") then
						local childName = childEntry:gsub("%.luau?$", "")
						if childName ~= "init" then
							local childMod = Instance.new("ModuleScript", childName)
							childMod._source = fullPath .. "/" .. childEntry
							mod:AddChild(childMod)
						end
					elseif fs.isDir(fullPath .. "/" .. childEntry) then
						local childTree = buildTree(fullPath .. "/" .. childEntry, childEntry)
						mod:AddChild(childTree)
					end
				end
				folder:AddChild(mod)
			else
				local child = buildTree(fullPath, dirName)
				folder:AddChild(child)
			end
		elseif entry:match("%.luau?$") then
			-- ModuleScript — name is filename without extension (.luau or .lua)
			local moduleName = entry:gsub("%.luau?$", "")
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
local sharedEnv: { [string]: any } = {} -- injected into every module's environment

-- Forward declarations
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
-- Module environment builder
-- ═══════════════════════════════════════════════════════════════════════════

buildModuleEnv = function(scriptInst: Instance): { [string]: any }
	local env: { [string]: any } = {
		script = scriptInst,
		_G = sharedG,
		require = customRequire,
	}
	-- Merge shared environment (game, services, print, etc.)
	for k, v in sharedEnv do
		env[k] = v
	end
	return env
end

-- ═══════════════════════════════════════════════════════════════════════════
-- RuntimeLib loader — loads the real roblox-ts RuntimeLib.lua
-- ═══════════════════════════════════════════════════════════════════════════

local function loadRuntimeLib(includePath: string): { [string]: any }
	-- Build a virtual tree for the include directory (RuntimeLib.lua + Promise.lua)
	local includeTree = buildTree(includePath, "include")

	local runtimeLibScript = includeTree:FindFirstChild("RuntimeLib")
	if not runtimeLibScript then
		error("RuntimeLib.lua not found in " .. includePath)
	end

	-- Load via customRequire — it handles require(script.Parent.Promise) internally
	local TS = customRequire(runtimeLibScript)
	return TS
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
	loadRuntimeLib = loadRuntimeLib,
	setEnv = function(key: string, value: any)
		sharedEnv[key] = value
	end,
	getEnv = function(key: string): any
		return sharedEnv[key]
	end,
	resetCache = function()
		for k in moduleCache do
			moduleCache[k] = nil
		end
		-- Clear ModuleScript keys and mock overrides from sharedG
		for k in sharedG do
			if type(k) ~= "string" then
				sharedG[k] = nil
			elseif string.sub(k, 1, 6) == "_mock" then
				sharedG[k] = nil
			end
		end
	end,
}
