--!strict
-- integration/HttpService.luau
-- Mock HttpService backed by @std/json and @lute/net.

local Inst = require("./Instance")
local json = require("@std/json")
local net = require("@lute/net")

return function(): Inst.Instance
	local inst = Inst.makeInstance("HttpService", "HttpService")

	function inst:JSONEncode(value: any): string
		return json.serialize(value)
	end

	function inst:JSONDecode(str: string): any
		return json.deserialize(str)
	end

	function inst:GenerateGUID(_wrap: boolean?): string
		math.randomseed(os.clock() * 1e9)
		local function h(n: number): string
			return string.format("%x", math.random(0, n))
		end
		return h(15):rep(8)
			.. "-"
			.. h(15):rep(4)
			.. "-4"
			.. h(15):rep(3)
			.. "-8"
			.. h(15):rep(3)
			.. "-"
			.. h(15):rep(12)
	end

	function inst:GetAsync(url: string, _noCache: boolean?, headers: { [string]: string }?): string
		local res = net.request({ url = url, method = "GET", headers = headers })
		if not res.ok then
			error("HttpService:GetAsync failed: " .. tostring(res.status))
		end
		return res.body
	end

	function inst:PostAsync(
		url: string,
		data: string,
		contentType: string?,
		_compress: boolean?,
		headers: { [string]: string }?
	): string
		local mergedHeaders: { [string]: string } = { ["Content-Type"] = contentType or "application/json" }
		if headers then
			for k, v in headers do
				mergedHeaders[k] = v
			end
		end
		local res = net.request({ url = url, method = "POST", headers = mergedHeaders, body = data })
		if not res.ok then
			error("HttpService:PostAsync failed: " .. tostring(res.status))
		end
		return res.body
	end

	return inst
end
