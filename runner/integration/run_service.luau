--!strict
-- integration/run_service.luau
-- Mock Roblox RunService for lute runner

local RunService = {
	Name = "RunService",
	ClassName = "RunService",
}

function RunService.IsServer(): boolean
	return true
end

function RunService.IsClient(): boolean
	return false
end

function RunService.IsStudio(): boolean
	return false
end

function RunService.IsRunning(): boolean
	return true
end

function RunService.IsEdit(): boolean
	return false
end

return RunService
