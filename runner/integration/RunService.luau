--!strict
-- integration/RunService.luau
-- Mock RunService that always reports server context.

local Inst = require("./Instance")

return function(): Inst.Instance
	local inst = Inst.makeInstance("RunService", "RunService")

	function inst:IsServer(): boolean
		return true
	end
	function inst:IsClient(): boolean
		return false
	end
	function inst:IsStudio(): boolean
		return false
	end
	function inst:IsRunning(): boolean
		return true
	end
	function inst:IsEdit(): boolean
		return false
	end

	return inst
end
