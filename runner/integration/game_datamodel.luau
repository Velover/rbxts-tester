--!strict
-- integration/game_datamodel.luau
-- Mock Roblox DataModel (the `game` global) for lute runner
-- Depends on: integration/http_service, integration/run_service

local exports = {}

function exports.init(deps: { HttpService: any, RunService: any }): any
	local cachedServices: { [string]: any } = {}

	local game = {
		Name = "Game",
		ClassName = "DataModel",
		Workspace = { Name = "Workspace", ClassName = "Workspace" },
		Players = { Name = "Players", ClassName = "Players" },
		Lighting = { Name = "Lighting", ClassName = "Lighting" },
		ReplicatedStorage = { Name = "ReplicatedStorage", ClassName = "ReplicatedStorage" },
		ServerScriptService = { Name = "ServerScriptService", ClassName = "ServerScriptService" },
		StarterGui = { Name = "StarterGui", ClassName = "StarterGui" },
		StarterPack = { Name = "StarterPack", ClassName = "StarterPack" },
		SoundService = { Name = "SoundService", ClassName = "SoundService" },
		HttpService = deps.HttpService,
		RunService = deps.RunService,
	}

	function game.GetService(self: any, serviceName: string): any
		if not cachedServices[serviceName] then
			local prebuilt = rawget(self, serviceName)
			cachedServices[serviceName] = prebuilt or { Name = serviceName, ClassName = serviceName }
		end
		return cachedServices[serviceName]
	end

	function game.FindService(self: any, serviceName: string): any?
		return rawget(self, serviceName) or cachedServices[serviceName]
	end

	function game.IsLoaded(): boolean
		return true
	end

	return game
end

return exports
