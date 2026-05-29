--!strict
-- integration/Instance.luau
-- Core Instance system: virtual Roblox Instance tree for module resolution.
-- Used by the runner and all mock services.

local fs = require("@std/fs")

-- ─── Types ───────────────────────────────────────────────────────────────────
export type Instance = {
	Name: string,
	ClassName: string,
	Parent: Instance?,
	_children: { [string]: Instance },
	_filePath: string?,
	WaitForChild: (self: Instance, childName: string) -> Instance,
	FindFirstChild: (self: Instance, childName: string) -> Instance?,
	GetService: (self: Instance, serviceName: string) -> Instance,
	FindService: (self: Instance, serviceName: string) -> Instance?,
}

-- ─── Factory ─────────────────────────────────────────────────────────────────
local function makeInstance(name: string, className: string, parent: Instance?): Instance
	local children: { [string]: Instance } = {}

	local inst: Instance = {
		Name = name,
		ClassName = className,
		Parent = parent,
		_children = children,
		_filePath = nil :: string?,
	}

	-- __index: property access falls through to children
	-- Handles game.Workspace, game.Players, etc.
	setmetatable(inst :: any, {
		__index = function(_self: any, key: string): any
			return children[key]
		end,
		__tostring = function(_self: any): string
			return name
		end,
	})

	function inst:WaitForChild(childName: string): Instance
		local child = self._children[childName]
		if not child then
			error("[Instance] WaitForChild: '" .. childName .. "' not found in " .. self.Name)
		end
		return child :: Instance
	end

	function inst:FindFirstChild(childName: string): Instance?
		return self._children[childName]
	end

	function inst:GetService(serviceName: string): Instance
		local service = self._children[serviceName]
		if not service then
			service = makeInstance(serviceName, serviceName, self)
			self._children[serviceName] = service
		end
		return service :: Instance
	end

	function inst:FindService(serviceName: string): Instance?
		return self._children[serviceName]
	end

	return inst
end

-- ─── Tree Helpers ────────────────────────────────────────────────────────────
local function addChild(parent: Instance, name: string, className: string, filePath: string?): Instance
	local child = makeInstance(name, className, parent)
	child._filePath = filePath
	parent._children[name] = child
	return child
end

--- Recursively maps a directory into a virtual Instance tree.
local function buildInstanceTree(parent: Instance, dirPath: string)
	if not fs.exists(dirPath) or fs.type(dirPath) ~= "dir" then
		return
	end

	local entries = fs.listDirectory(dirPath)
	for _, entry in entries do
		local entryName = entry.name :: string
		local entryType = entry.type :: string
		local fullPath = dirPath .. "/" .. entryName

		if entryType == "dir" then
			local folder = addChild(parent, entryName, "Folder")
			buildInstanceTree(folder, fullPath)
		else
			local modName = entryName:match("^(.+)%.luau$") or entryName:match("^(.+)%.lua$")
			if modName then
				addChild(parent, modName, "ModuleScript", fullPath)
			end
		end
	end
end

--- Finds a ModuleScript in the tree by its file path.
local function findByFilePath(inst: Instance, targetPath: string): Instance?
	if inst._filePath == targetPath then
		return inst
	end
	for _, child in inst._children do
		local found = findByFilePath(child, targetPath)
		if found then
			return found
		end
	end
	return nil
end

return {
	makeInstance = makeInstance,
	addChild = addChild,
	buildInstanceTree = buildInstanceTree,
	findByFilePath = findByFilePath,
}
