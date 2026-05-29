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
	Archivable: boolean,
	_children: { Instance },
	_source: string?, -- file path for ModuleScripts
	_cached: any?, -- cached require result
	_env: { [string]: any }?, -- per-module environment override
	_destroyed: boolean?,
	_tags: { string }?,
	_attributes: { [string]: any }?,
	-- Signals (lazily created)
	ChildAdded: RBXScriptSignal?,
	ChildRemoved: RBXScriptSignal?,
	AncestryChanged: RBXScriptSignal?,
	DescendantAdded: RBXScriptSignal?,
	DescendantRemoving: RBXScriptSignal?,
	Destroying: RBXScriptSignal?,
}

-- ═══════════════════════════════════════════════════════════════════════════
-- RBXScriptSignal / RBXScriptConnection
-- ═══════════════════════════════════════════════════════════════════════════

export type RBXScriptConnection = {
	Connected: boolean,
	Disconnect: (self: RBXScriptConnection) -> (),
}

export type RBXScriptSignal = {
	Connect: (self: RBXScriptSignal, callback: (...any) -> ()) -> RBXScriptConnection,
	Wait: (self: RBXScriptSignal) -> ...any,
	Once: (self: RBXScriptSignal, callback: (...any) -> ()) -> RBXScriptConnection,
}

local SignalMetatable: RBXScriptSignal = {} :: any
SignalMetatable.__index = SignalMetatable

function SignalMetatable:Connect(callback: (...any) -> ()): RBXScriptConnection
	local signal = self :: any
	local connections = signal._connections

	local connection: RBXScriptConnection = {
		Connected = true,
		Disconnect = function(conn: RBXScriptConnection)
			if conn.Connected then
				conn.Connected = false
				for i, c in connections do
					if c == conn then
						table.remove(connections, i)
						break
					end
				end
			end
		end,
	}

	table.insert(connections, connection)
	signal._callbacks[connection] = callback
	return connection
end

function SignalMetatable:Wait(): ...any
	local signal = self :: any
	local thread = coroutine.running()
	local conn: RBXScriptConnection
	conn = self:Connect(function(...)
		conn:Disconnect()
		coroutine.resume(thread, ...)
	end)
	return coroutine.yield()
end

function SignalMetatable:Once(callback: (...any) -> ()): RBXScriptConnection
	local conn: RBXScriptConnection
	conn = self:Connect(function(...)
		conn:Disconnect()
		callback(...)
	end)
	return conn
end

local function createSignal(): RBXScriptSignal
	local signal = setmetatable({
		_connections = {} :: { RBXScriptConnection },
		_callbacks = {} :: { [RBXScriptConnection]: (...any) -> () },
	}, SignalMetatable) :: any
	return signal
end

local function fireSignal(signal: RBXScriptSignal, ...: any)
	local sig = signal :: any
	-- Copy to avoid issues if callbacks disconnect during iteration
	local snapshot = table.clone(sig._connections)
	for _, conn in snapshot do
		if conn.Connected then
			local cb = sig._callbacks[conn]
			if cb then
				cb(...)
			end
		end
	end
end

local function disconnectAllSignals(signal: RBXScriptSignal)
	local sig = signal :: any
	for _, conn in sig._connections do
		conn.Connected = false
	end
	table.clear(sig._connections)
	table.clear(sig._callbacks)
end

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
	-- Lazily create signals on access
	if
		key == "ChildAdded"
		or key == "ChildRemoved"
		or key == "AncestryChanged"
		or key == "DescendantAdded"
		or key == "DescendantRemoving"
		or key == "Destroying"
	then
		return getOrCreateSignal(self, key)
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
					-- Fire ChildRemoved on old parent
					local oldSignals = signals[oldParent]
					if oldSignals and oldSignals.ChildRemoved then
						fireSignal(oldSignals.ChildRemoved, self)
					end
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
				-- Fire ChildAdded on new parent
				local newSignals = signals[value]
				if newSignals and newSignals.ChildAdded then
					fireSignal(newSignals.ChildAdded, self)
				end
			end
		end
		-- Fire AncestryChanged on self
		local selfSignals = signals[self]
		if selfSignals and selfSignals.AncestryChanged then
			fireSignal(selfSignals.AncestryChanged, self, value)
		end
	else
		rawset(self, key, value)
	end
end

function Instance.new(className: string, name: string): Instance
	local inst = setmetatable({
		ClassName = className,
		Name = name,
		Archivable = true,
		_children = {} :: { Instance },
		_source = nil :: string?,
		_cached = nil :: any,
		_env = nil,
		_destroyed = nil,
		_tags = nil,
		_attributes = nil,
	}, Instance) :: any
	parents[inst] = nil
	return inst
end

-- Signals stored externally so __index doesn't interfere
local signals: { [Instance]: { [string]: RBXScriptSignal } } = {}

-- Lazily get or create a signal on an instance
local function getOrCreateSignal(inst: Instance, field: string): RBXScriptSignal
	local instSignals = signals[inst]
	if not instSignals then
		instSignals = {}
		signals[inst] = instSignals
	end
	local sig = instSignals[field]
	if not sig then
		sig = createSignal()
		instSignals[field] = sig
	end
	return sig
end

function Instance:AddChild(child: Instance)
	table.insert(self._children, child)
	parents[child] = self
	-- Fire ChildAdded on self
	local selfSignals = signals[self]
	if selfSignals and selfSignals.ChildAdded then
		fireSignal(selfSignals.ChildAdded, child)
	end
	-- Fire AncestryChanged on child
	local childSignals = signals[child]
	if childSignals and childSignals.AncestryChanged then
		fireSignal(childSignals.AncestryChanged, child, self)
	end
	-- Fire DescendantAdded on self and all ancestors
	local ancestor: Instance? = self
	while ancestor do
		local ancestorSignals = signals[ancestor]
		if ancestorSignals and ancestorSignals.DescendantAdded then
			fireSignal(ancestorSignals.DescendantAdded, child)
		end
		ancestor = parents[ancestor]
	end
end

function Instance:FindFirstChild(name: string, recursive: boolean?): Instance?
	for _, child in self._children do
		if child.Name == name then
			return child
		end
	end
	if recursive then
		for _, child in self._children do
			local found = child:FindFirstChild(name, true)
			if found then
				return found
			end
		end
	end
	return nil
end

function Instance:FindFirstChildOfClass(className: string): Instance?
	for _, child in self._children do
		if child.ClassName == className then
			return child
		end
	end
	return nil
end

function Instance:FindFirstChildWhichIsA(className: string, recursive: boolean?): Instance?
	for _, child in self._children do
		if child:IsA(className) then
			return child
		end
	end
	if recursive then
		for _, child in self._children do
			local found = child:FindFirstChildWhichIsA(className, true)
			if found then
				return found
			end
		end
	end
	return nil
end

function Instance:FindFirstAncestor(name: string): Instance?
	local obj = parents[self]
	while obj do
		if obj.Name == name then
			return obj
		end
		obj = parents[obj]
	end
	return nil
end

function Instance:FindFirstAncestorOfClass(className: string): Instance?
	local obj = parents[self]
	while obj do
		if obj.ClassName == className then
			return obj
		end
		obj = parents[obj]
	end
	return nil
end

function Instance:FindFirstAncestorWhichIsA(className: string): Instance?
	local obj = parents[self]
	while obj do
		if obj:IsA(className) then
			return obj
		end
		obj = parents[obj]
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

function Instance:GetDescendants(): { Instance }
	local result: { Instance } = {}
	local function collect(parent: Instance)
		for _, child in parent._children do
			table.insert(result, child)
			collect(child)
		end
	end
	collect(self)
	return result
end

function Instance:ClearAllChildren()
	for i = #self._children, 1, -1 do
		local child = self._children[i]
		child:Destroy()
	end
end

function Instance:Clone(): Instance?
	if not self.Archivable then
		return nil
	end
	local copy = Instance.new(self.ClassName, self.Name)
	copy.Archivable = self.Archivable
	-- Copy tags
	if self._tags then
		copy._tags = table.clone(self._tags)
	end
	-- Copy attributes
	if self._attributes then
		copy._attributes = table.clone(self._attributes)
	end
	-- Clone children recursively
	for _, child in self._children do
		local childClone = child:Clone()
		if childClone then
			copy:AddChild(childClone)
		end
	end
	return copy
end

function Instance:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	-- Fire Destroying signal
	local selfSignals = signals[self]
	if selfSignals and selfSignals.Destroying then
		fireSignal(selfSignals.Destroying)
	end
	-- Destroy children first
	for _, child in self._children do
		child:Destroy()
	end
	-- Disconnect all signals
	if selfSignals then
		for _, sig in selfSignals do
			disconnectAllSignals(sig)
		end
		signals[self] = nil
	end
	-- Remove from parent
	local parent = parents[self]
	if parent and parent._children then
		local children = parent._children
		for i = #children, 1, -1 do
			if children[i] == self then
				table.remove(children, i)
				break
			end
		end
	end
	parents[self] = nil
end

function Instance:IsAncestorOf(descendant: Instance): boolean
	local obj = parents[descendant]
	while obj do
		if obj == self then
			return true
		end
		obj = parents[obj]
	end
	return false
end

function Instance:IsDescendantOf(ancestor: Instance): boolean
	return ancestor:IsAncestorOf(self)
end

-- Tags
function Instance:AddTag(tag: string)
	if not self._tags then
		self._tags = {}
	end
	for _, t in self._tags do
		if t == tag then
			return
		end
	end
	table.insert(self._tags, tag)
end

function Instance:RemoveTag(tag: string)
	if not self._tags then
		return
	end
	for i, t in self._tags do
		if t == tag then
			table.remove(self._tags, i)
			return
		end
	end
end

function Instance:HasTag(tag: string): boolean
	if not self._tags then
		return false
	end
	for _, t in self._tags do
		if t == tag then
			return true
		end
	end
	return false
end

function Instance:GetTags(): { string }
	if not self._tags then
		return {}
	end
	return table.clone(self._tags)
end

-- Attributes
function Instance:GetAttribute(attribute: string): any
	if not self._attributes then
		return nil
	end
	return self._attributes[attribute]
end

function Instance:SetAttribute(attribute: string, value: any)
	if not self._attributes then
		self._attributes = {}
	end
	self._attributes[attribute] = value
end

function Instance:GetAttributes(): { [string]: any }
	if not self._attributes then
		return {}
	end
	local result = {}
	for k, v in self._attributes do
		result[k] = v
	end
	return result
end

function Instance:RemoveChild(child: Instance)
	local children = self._children
	for i = #children, 1, -1 do
		if children[i] == child then
			table.remove(children, i)
			parents[child] = nil
			-- Fire ChildRemoved
			local selfSignals = signals[self]
			if selfSignals and selfSignals.ChildRemoved then
				fireSignal(selfSignals.ChildRemoved, child)
			end
			-- Fire AncestryChanged on child
			local childSignals = signals[child]
			if childSignals and childSignals.AncestryChanged then
				fireSignal(childSignals.AncestryChanged, child, nil)
			end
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
		-- Clear all signal connections
		for _, instSignals in signals do
			for _, sig in instSignals do
				disconnectAllSignals(sig)
			end
		end
		table.clear(signals)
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
