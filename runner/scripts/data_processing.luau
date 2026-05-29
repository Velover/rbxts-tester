--!strict
-- scripts/data_processing.luau
-- Example: process some data, write results to a file.
-- Shows how a typical one-shot test/utility script would look.

local fs = require("@lune/fs")
local serde = require("@lune/serde")

-- ── Initial setup print ────────────────────────────────────────────────────
print("Script:", script.Name, "| Parent:", script.Parent and script.Parent.Name or "(none)")

-- ── Simulate fetching data from a service ─────────────────────────────────
local ServerScriptService = game:GetService("ServerScriptService")
print("Using service:", ServerScriptService.Name)

-- ── Build a dataset ────────────────────────────────────────────────────────
type Item = { id: number, name: string, value: number }

local items: { Item } = {
	{ id = 1, name = "Sword", value = 150 },
	{ id = 2, name = "Shield", value = 200 },
	{ id = 3, name = "Potion", value = 50 },
	{ id = 4, name = "Bow", value = 120 },
	{ id = 5, name = "Staff", value = 175 },
}

-- ── Store total in _G so other scripts can read it ─────────────────────────
local total = 0
for _, item in items do
	total += item.value
end
_G.totalItemValue = total
print(string.format("Total item value: %d  (stored in _G.totalItemValue)", total))

-- ── Filter expensive items ─────────────────────────────────────────────────
local expensive: { Item } = {}
for _, item in items do
	if item.value >= 150 then
		table.insert(expensive, item)
	end
end

print("Expensive items (value >= 150):")
for _, item in expensive do
	print(string.format("  [%d] %s — %d gold", item.id, item.name, item.value))
end

-- ── Serialize result and write to a temp file ──────────────────────────────
local result = {
	script = script.Name,
	totalValue = total,
	expensive = expensive,
}

local json = serde.encode("json", result)

local outDir = "output"
if not fs.isDir(outDir) then
	fs.writeDir(outDir)
end
fs.writeFile(outDir .. "/data_result.json", json)
print("Wrote results to", outDir .. "/data_result.json")

warn("Remember to clear the output/ folder between test runs if needed.")
