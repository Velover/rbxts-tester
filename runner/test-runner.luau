--!strict
-- test-runner.luau
-- Discovers and runs .test.luau files from a roblox-ts compiled output directory.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local stdio = require("@lune/stdio")
local serde = require("@lune/serde")

local instanceLib = require("./integration/instance")
local servicesLib = require("./integration/services")

local Instance = instanceLib.Instance
local buildTree = instanceLib.buildTree
local customRequire = instanceLib.customRequire
local sharedG = instanceLib.sharedG
local loadRuntimeLib = instanceLib.loadRuntimeLib
local setEnv = instanceLib.setEnv

-- ═══════════════════════════════════════════════════════════════════════════
-- Path helpers
-- ═══════════════════════════════════════════════════════════════════════════

local function normalizePath(p: string): string
	local normalized = p:gsub("\\", "/")
	local parts: { string } = {}
	for segment in normalized:gmatch("[^/]+") do
		if segment == ".." and #parts > 0 then
			table.remove(parts)
		elseif segment ~= "." then
			table.insert(parts, segment)
		end
	end
	return table.concat(parts, "/")
end

local function patternEscape(s: string): string
	return s:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0")
end

local function getCwd(): string
	return normalizePath((process :: any).cwd)
end

-- ═══════════════════════════════════════════════════════════════════════════
-- DataModel (game) builder
-- ═══════════════════════════════════════════════════════════════════════════

local cachedServices: { [string]: any } = {}

local function buildDataModel(): { [string]: any }
	local game = {
		Name = "Game",
		ClassName = "DataModel",
		Workspace = Instance.new("Workspace", "Workspace"),
		Players = Instance.new("Players", "Players"),
		Lighting = Instance.new("Lighting", "Lighting"),
		ReplicatedStorage = Instance.new("ReplicatedStorage", "ReplicatedStorage"),
		ServerScriptService = Instance.new("ServerScriptService", "ServerScriptService"),
		StarterGui = Instance.new("StarterGui", "StarterGui"),
		StarterPack = Instance.new("StarterPack", "StarterPack"),
		SoundService = Instance.new("SoundService", "SoundService"),
		HttpService = servicesLib.HttpService,
		RunService = servicesLib.RunService,
	}

	function game.GetService(self: any, serviceName: string): any
		if not cachedServices[serviceName] then
			local prebuilt = rawget(self, serviceName)
			cachedServices[serviceName] = if prebuilt ~= nil then prebuilt else Instance.new(serviceName, serviceName)
		end
		return cachedServices[serviceName]
	end

	function game.FindService(self: any, serviceName: string): any
		return rawget(self, serviceName) or cachedServices[serviceName]
	end

	return game
end

-- ═══════════════════════════════════════════════════════════════════════════
-- tsconfig.json parser
-- ═══════════════════════════════════════════════════════════════════════════

local function parseTsconfig(projectDir: string): { outDir: string? }
	local tsconfigPath = projectDir .. "/tsconfig.json"
	if not fs.isFile(tsconfigPath) then
		error("tsconfig.json not found in: " .. projectDir)
	end

	local raw = fs.readFile(tsconfigPath)
	local cleaned = raw:gsub("//[^\n]*", ""):gsub("/%*.-%*/", "")

	local ok, parsed = pcall(serde.decode, "json", cleaned)
	if not ok then
		error("Failed to parse tsconfig.json: " .. tostring(parsed))
	end

	local co = parsed.compilerOptions or {}
	return {
		outDir = co.outDir,
	}
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Test discovery
-- ═══════════════════════════════════════════════════════════════════════════

local function findTestFiles(dir: string): { string }
	local results: { string } = {}

	local function scan(d: string)
		if not fs.isDir(d) then
			return
		end
		for _, entry in fs.readDir(d) do
			local fullPath = normalizePath(d .. "/" .. entry)
			if fs.isDir(fullPath) then
				scan(fullPath)
			elseif entry:match("%.test%.luau$") then
				table.insert(results, fullPath)
			end
		end
	end

	scan(dir)
	table.sort(results)
	return results
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Packages directory mounter (lazy node_modules/@rbxts detection)
-- ═══════════════════════════════════════════════════════════════════════════

local function mountDir(dirPath: string, name: string): Instance
	local root = Instance.new("Folder", name)
	local entries = fs.readDir(dirPath)
	table.sort(entries)
	for _, entry in entries do
		local fullPath = dirPath .. "/" .. entry
		if fs.isDir(fullPath) then
			local dirName = entry:gsub("/$", "")
			-- Check for init.lua/init.luau — if present, directory IS a ModuleScript
			local initFile: string? = nil
			if fs.isFile(fullPath .. "/init.luau") then
				initFile = fullPath .. "/init.luau"
			elseif fs.isFile(fullPath .. "/init.lua") then
				initFile = fullPath .. "/init.lua"
			end
			if initFile then
				local mod = Instance.new("ModuleScript", dirName)
				mod._source = initFile
				-- Mount sibling files and subdirs as children
				for _, childEntry in fs.readDir(fullPath) do
					if childEntry:match("%.luau?$") then
						local childName = childEntry:gsub("%.luau?$", "")
						if childName ~= "init" then
							local childMod = Instance.new("ModuleScript", childName)
							childMod._source = fullPath .. "/" .. childEntry
							mod:AddChild(childMod)
						end
					elseif fs.isDir(fullPath .. "/" .. childEntry) then
						local childDirPath = fullPath .. "/" .. childEntry
						local childInit: string? = nil
						if fs.isFile(childDirPath .. "/init.luau") then
							childInit = childDirPath .. "/init.luau"
						elseif fs.isFile(childDirPath .. "/init.lua") then
							childInit = childDirPath .. "/init.lua"
						end
						if childInit then
							-- Subdirectory is also a ModuleScript
							local childMod = Instance.new("ModuleScript", childEntry)
							childMod._source = childInit
							for _, grandchild in fs.readDir(childDirPath) do
								if grandchild:match("%.luau?$") then
									local gcName = grandchild:gsub("%.luau?$", "")
									if gcName ~= "init" then
										local gcMod = Instance.new("ModuleScript", gcName)
										gcMod._source = childDirPath .. "/" .. grandchild
										childMod:AddChild(gcMod)
									end
								elseif fs.isDir(childDirPath .. "/" .. grandchild) then
									local gcTree = mountDir(childDirPath .. "/" .. grandchild, grandchild)
									childMod:AddChild(gcTree)
								end
							end
							mod:AddChild(childMod)
						else
							local childTree = mountDir(childDirPath, childEntry)
							mod:AddChild(childTree)
						end
					end
				end
				root:AddChild(mod)
			else
				local child = mountDir(fullPath, dirName)
				root:AddChild(child)
			end
		elseif entry:match("%.luau?$") then
			local moduleName = entry:gsub("%.luau?$", "")
			local mod = Instance.new("ModuleScript", moduleName)
			mod._source = fullPath
			root:AddChild(mod)
		end
	end
	return root
end

local function mountPackagesDir(parent: Instance, packagesPath: string): number
	local count = 0
	for _, pkgName in fs.readDir(packagesPath) do
		local pkgPath = packagesPath .. "/" .. pkgName
		if not fs.isDir(pkgPath) then
			continue
		end
		count += 1

		-- Check for init.luau/init.lua at package root
		local rootInit: string? = nil
		if fs.isFile(pkgPath .. "/init.luau") then
			rootInit = pkgPath .. "/init.luau"
		elseif fs.isFile(pkgPath .. "/init.lua") then
			rootInit = pkgPath .. "/init.lua"
		end

		if rootInit then
			-- Package root IS a ModuleScript (e.g. charm, services)
			local mod = Instance.new("ModuleScript", pkgName)
			mod._source = rootInit
			for _, childEntry in fs.readDir(pkgPath) do
				if childEntry:match("%.luau?$") then
					local childName = childEntry:gsub("%.luau?$", "")
					if childName ~= "init" then
						local childMod = Instance.new("ModuleScript", childName)
						childMod._source = pkgPath .. "/" .. childEntry
						mod:AddChild(childMod)
					end
				elseif fs.isDir(pkgPath .. "/" .. childEntry) then
					-- Single pass: check for nested init.luau first, then fallback to Folder
					local childDirPath = pkgPath .. "/" .. childEntry
					local childInit: string? = nil
					if fs.isFile(childDirPath .. "/init.luau") then
						childInit = childDirPath .. "/init.luau"
					elseif fs.isFile(childDirPath .. "/init.lua") then
						childInit = childDirPath .. "/init.lua"
					end
					if childInit then
						local childMod = Instance.new("ModuleScript", childEntry)
						childMod._source = childInit
						for _, grandchild in fs.readDir(childDirPath) do
							if grandchild:match("%.luau?$") then
								local gcName = grandchild:gsub("%.luau?$", "")
								if gcName ~= "init" then
									local gcMod = Instance.new("ModuleScript", gcName)
									gcMod._source = childDirPath .. "/" .. grandchild
									childMod:AddChild(gcMod)
								end
							elseif fs.isDir(childDirPath .. "/" .. grandchild) then
								local gcTree = mountDir(childDirPath .. "/" .. grandchild, grandchild)
								childMod:AddChild(gcTree)
							end
						end
						mod:AddChild(childMod)
					else
						local childTree = mountDir(childDirPath, childEntry)
						mod:AddChild(childTree)
					end
				end
			end
			parent:AddChild(mod)
		elseif
			fs.isDir(pkgPath .. "/out")
			and (fs.isFile(pkgPath .. "/out/init.luau") or fs.isFile(pkgPath .. "/out/init.lua"))
		then
			-- Package has out/init.luau (compiled output, e.g. api-dump-fetcher, zlib, base64)
			-- Compiled code does: TS.getModule(script, "@rbxts", "zlib").out
			-- So the package must be a Folder with "out" as a child ModuleScript
			local pkgFolder = Instance.new("Folder", pkgName)
			local outPath = pkgPath .. "/out"
			local outInit: string? = nil
			if fs.isFile(outPath .. "/init.luau") then
				outInit = outPath .. "/init.luau"
			elseif fs.isFile(outPath .. "/init.lua") then
				outInit = outPath .. "/init.lua"
			end
			if outInit then
				local outMod = Instance.new("ModuleScript", "out")
				outMod._source = outInit
				for _, childEntry in fs.readDir(outPath) do
					if childEntry:match("%.luau?$") then
						local childName = childEntry:gsub("%.luau?$", "")
						if childName ~= "init" then
							local childMod = Instance.new("ModuleScript", childName)
							childMod._source = outPath .. "/" .. childEntry
							outMod:AddChild(childMod)
						end
					elseif fs.isDir(outPath .. "/" .. childEntry) then
						local childTree = mountDir(outPath .. "/" .. childEntry, childEntry)
						outMod:AddChild(childTree)
					end
				end
				pkgFolder:AddChild(outMod)
			end
			parent:AddChild(pkgFolder)
		else
			-- Fallback: mount as Folder tree
			local pkgTree = mountDir(pkgPath, pkgName)
			parent:AddChild(pkgTree)
		end
	end
	return count
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Custom print/warn
-- ═══════════════════════════════════════════════════════════════════════════

local function customPrint(...: any)
	stdio.write(stdio.color("cyan") .. "[print]" .. stdio.color("reset") .. " ")
	local parts: { string } = {}
	for _, v in { ... } do
		table.insert(parts, tostring(v))
	end
	print(table.concat(parts, "\t"))
end

local function customWarn(...: any)
	stdio.write(stdio.color("yellow") .. "[warn] " .. stdio.color("reset") .. " ")
	local parts: { string } = {}
	for _, v in { ... } do
		table.insert(parts, tostring(v))
	end
	print(table.concat(parts, "\t"))
end

-- ═══════════════════════════════════════════════════════════════════════════
-- ModuleScript loader — uses setfenv to inject environment
-- ═══════════════════════════════════════════════════════════════════════════

local function loadModuleScript(modScript: Instance, env: { [string]: any }): (boolean, string?)
	if not modScript._source then
		return false, "no source file for " .. modScript.Name
	end
	if not fs.isFile(modScript._source :: string) then
		return false, "file not found: " .. (modScript._source :: string)
	end

	local source = fs.readFile(modScript._source :: string)

	local loadOk, fn = pcall(luau.load, source, modScript.Name)
	if not loadOk then
		return false, "compile error: " .. tostring(fn)
	end

	setfenv(fn :: any, setmetatable(env, { __index = getfenv(0) }))

	local runOk, runErr = pcall(fn :: () -> ())
	if not runOk then
		return false, "runtime error: " .. tostring(runErr)
	end

	return true, nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Navigate tree to find a ModuleScript by dotted path
-- ═══════════════════════════════════════════════════════════════════════════

local function findModuleInTree(tree: Instance, path: string): Instance?
	local current: Instance? = tree
	for part in path:gmatch("[^/]+") do
		if not current then
			return nil
		end
		current = current:FindFirstChild(part)
	end
	return current
end

-- ═══════════════════════════════════════════════════════════════════════════
-- Main entry point
-- ═══════════════════════════════════════════════════════════════════════════

export type RunResult = {
	total: number,
	passed: number,
	failed: number,
	failedTests: { string },
}

local function runTests(projectDir: string): RunResult
	local config = parseTsconfig(projectDir)
	if not config.outDir then
		error("tsconfig.json must have compilerOptions.outDir set")
	end

	local absProjectDir = projectDir
	if not projectDir:match("^%a:") then
		absProjectDir = getCwd() .. "/" .. projectDir
	end
	absProjectDir = normalizePath(absProjectDir)

	local outDir = config.outDir
	if not outDir:match("^%a:") then
		outDir = absProjectDir .. "/" .. outDir
	end
	outDir = normalizePath(outDir)

	if not fs.isDir(outDir) then
		error("outDir not found: " .. outDir .. " — did you run `bun run build`?")
	end

	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset"))
	print("Project: " .. absProjectDir)
	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset"))
	print("outDir:  " .. outDir)

	local testFiles = findTestFiles(outDir)
	if #testFiles == 0 then
		stdio.write(stdio.color("yellow") .. "[runner] " .. stdio.color("reset"))
		print("No .test.luau files found in " .. outDir)
		return { total = 0, passed = 0, failed = 0, failedTests = {} }
	end

	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset"))
	print(string.format("Found %d test file(s):", #testFiles))
	for _, f in testFiles do
		print("  • " .. f:gsub("^" .. patternEscape(outDir) .. "/?", ""))
	end

	local rootTree = buildTree(outDir, "out")

	-- Lazy detection: mount node_modules/@rbxts packages into the tree
	local packagesPath = normalizePath(absProjectDir .. "/node_modules/@rbxts")
	if fs.isDir(packagesPath) then
		local nmFolder = Instance.new("Folder", "node_modules")
		local rbxtsFolder = Instance.new("Folder", "@rbxts")
		nmFolder:AddChild(rbxtsFolder)
		rootTree:AddChild(nmFolder)
		local pkgCount = mountPackagesDir(rbxtsFolder, packagesPath)
		stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset"))
		print("Mounted node_modules/@rbxts (" .. pkgCount .. " packages)")
	end

	instanceLib.resetCache()
	for k in sharedG do
		sharedG[k] = nil
	end
	sharedG["test_env"] = true

	local game = buildDataModel()

	-- Set up shared environment — injected into ALL loaded modules (not just test files)
	setEnv("game", game)
	setEnv("workspace", game.Workspace)
	setEnv("print", customPrint)
	setEnv("warn", customWarn)
	setEnv("tick", servicesLib.tick)
	setEnv("task", servicesLib.task)
	setEnv("DateTime", servicesLib.DateTimeService)
	setEnv("wait", servicesLib.task.wait)
	setEnv("spawn", servicesLib.task.spawn)
	setEnv("delay", servicesLib.task.delay)
	setEnv("Lune", {
		fs = fs,
		serde = serde,
		process = process,
		stdio = stdio,
		task = require("@lune/task"),
		datetime = require("@lune/datetime"),
	})

	-- Resolve include path (runner/integration/ where RuntimeLib.lua + Promise.lua are bundled)
	local runnerDir = getCwd()
	local includePath = normalizePath(runnerDir .. "/integration")
	if not fs.isDir(includePath) then
		error(
			"Include directory not found: "
				.. includePath
				.. "\nExpected RuntimeLib.lua and Promise.lua in runner/integration/"
		)
	end

	-- Load the real roblox-ts RuntimeLib — gives us TS.import, TS.getModule, etc.
	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset"))
	print("Loading RuntimeLib from " .. includePath)
	local TS = loadRuntimeLib(includePath)

	local function makeEnv(scriptInst: Instance): { [string]: any }
		-- Register TS for this script (roblox-ts convention: local TS = _G[script])
		sharedG[scriptInst] = TS

		return {
			game = game,
			workspace = game.Workspace,
			script = scriptInst,
			_G = sharedG,
			print = customPrint,
			warn = customWarn,
			require = customRequire,
			tick = servicesLib.tick,
			task = servicesLib.task,
			DateTime = servicesLib.DateTimeService,
			wait = servicesLib.task.wait,
			spawn = servicesLib.task.spawn,
			delay = servicesLib.task.delay,
			Lune = {
				fs = fs,
				serde = serde,
				process = process,
				stdio = stdio,
				task = require("@lune/task"),
				datetime = require("@lune/datetime"),
			},
		}
	end

	local totalPassed = 0
	local totalFailed = 0
	local allFailedTests: { string } = {}

	for _, testFile in testFiles do
		local rel = testFile:gsub("^" .. patternEscape(outDir) .. "/?", "")
		local modName = rel:gsub("%.luau$", "")

		local modScript = findModuleInTree(rootTree, modName)
		if not modScript then
			stdio.write(stdio.color("red") .. "[runner] " .. stdio.color("reset"))
			warn("Could not find ModuleScript for: " .. modName)
			totalFailed += 1
			table.insert(allFailedTests, rel .. " (not found in tree)")
			continue
		end

		stdio.write(stdio.color("green") .. "\n[runner] " .. stdio.color("reset"))
		print("Running: " .. rel)

		-- Reset module cache so each test file gets fresh imports
		instanceLib.resetCache()
		sharedG[modScript] = TS

		local env = makeEnv(modScript)
		local ok, err = loadModuleScript(modScript, env)

		if ok then
			totalPassed += 1
		else
			stdio.write(stdio.color("red") .. "[runner] " .. stdio.color("reset"))
			warn(tostring(err))
			totalFailed += 1
			table.insert(allFailedTests, rel .. " (" .. tostring(err) .. ")")
		end
	end

	print("\n" .. string.rep("─", 60))
	stdio.write(stdio.color("green") .. "[runner] " .. stdio.color("reset"))
	print(string.format("Test files: %d passed, %d failed out of %d", totalPassed, totalFailed, #testFiles))

	if #allFailedTests > 0 then
		for _, f in allFailedTests do
			stdio.write(stdio.color("red") .. "  FAILED: " .. stdio.color("reset"))
			print(f)
		end
	end

	return {
		total = #testFiles,
		passed = totalPassed,
		failed = totalFailed,
		failedTests = allFailedTests,
	}
end

return {
	runTests = runTests,
	findTestFiles = findTestFiles,
	parseTsconfig = parseTsconfig,
}
