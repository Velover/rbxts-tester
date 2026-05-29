--!strict
-- integration/serde.luau
-- JSON encode/decode via @std/json

local json = require("@std/json")

local exports = {}

function exports.jsonEncode(value: any): string
	return json.serialize(value)
end

function exports.jsonDecode(jsonStr: string): any
	return json.deserialize(jsonStr)
end

return exports
