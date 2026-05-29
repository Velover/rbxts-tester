--!strict
-- integration/Game.luau
-- Mock Roblox DataModel that assembles all services.

local Inst = require("./Instance")
local createHttpService = require("./HttpService")
local createRunService = require("./RunService")

return function(): Inst.Instance
	local game = Inst.makeInstance("Game", "DataModel")

	-- Rich service implementations
	game._children["HttpService"] = createHttpService()
	game._children["RunService"] = createRunService()

	-- Stub services (created on demand via GetService)
	game._children["Workspace"] = Inst.makeInstance("Workspace", "Workspace", game)
	game._children["Players"] = Inst.makeInstance("Players", "Players", game)
	game._children["Lighting"] = Inst.makeInstance("Lighting", "Lighting", game)
	game._children["StarterGui"] = Inst.makeInstance("StarterGui", "StarterGui", game)
	game._children["StarterPack"] = Inst.makeInstance("StarterPack", "StarterPack", game)
	game._children["SoundService"] = Inst.makeInstance("SoundService", "SoundService", game)
	game._children["ServerScriptService"] = Inst.makeInstance("ServerScriptService", "ServerScriptService", game)
	game._children["ReplicatedStorage"] = Inst.makeInstance("ReplicatedStorage", "ReplicatedStorage", game)

	return game
end
