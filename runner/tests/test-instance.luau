--!strict
-- test-instance.luau
-- Tests for Instance reparenting, __newindex, GetChildren, RemoveChild

local instanceLib = require("../integration/instance")
local Instance = instanceLib.Instance

local passed = 0
local failed = 0

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		print("  ✓ " .. name)
		passed += 1
	else
		warn("  ✗ " .. name .. ": " .. tostring(err))
		failed += 1
	end
end

local function expect(value: any)
	return {
		toBe = function(expected: any)
			if value ~= expected then
				error("Expected " .. tostring(expected) .. " but got " .. tostring(value), 3)
			end
		end,
		toBeNil = function()
			if value ~= nil then
				error("Expected nil but got " .. tostring(value), 3)
			end
		end,
		toBeTruthy = function()
			if not value then
				error("Expected truthy but got " .. tostring(value), 3)
			end
		end,
	}
end

print("\n[instance-tests] Running Instance tests...\n")

-- ═══════════════════════════════════════════════════════════════════
-- Basic Instance creation
-- ═══════════════════════════════════════════════════════════════════

test("Instance.new creates with correct ClassName and Name", function()
	local inst = Instance.new("Folder", "MyFolder")
	expect(inst.ClassName).toBe("Folder")
	expect(inst.Name).toBe("MyFolder")
	expect(inst.Parent).toBeNil()
end)

test("Instance.new creates ModuleScript", function()
	local mod = Instance.new("ModuleScript", "MyModule")
	expect(mod.ClassName).toBe("ModuleScript")
	expect(mod.Name).toBe("MyModule")
end)

-- ═══════════════════════════════════════════════════════════════════
-- AddChild and FindFirstChild
-- ═══════════════════════════════════════════════════════════════════

test("AddChild sets Parent and child is findable", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("Folder", "Child")
	parent:AddChild(child)
	expect(child.Parent).toBe(parent)
	expect(parent:FindFirstChild("Child")).toBe(child)
end)

test("FindFirstChild returns nil for missing child", function()
	local parent = Instance.new("Folder", "Parent")
	expect(parent:FindFirstChild("Missing")).toBeNil()
end)

test("GetChildren returns all children", function()
	local parent = Instance.new("Folder", "Parent")
	local a = Instance.new("Folder", "A")
	local b = Instance.new("Folder", "B")
	parent:AddChild(a)
	parent:AddChild(b)
	local children = parent:GetChildren()
	expect(#children).toBe(2)
end)

-- ═══════════════════════════════════════════════════════════════════
-- __newindex: Parent reparenting
-- ═══════════════════════════════════════════════════════════════════

test("Setting Parent moves child to new parent", function()
	local oldParent = Instance.new("Folder", "OldParent")
	local newParent = Instance.new("Folder", "NewParent")
	local child = Instance.new("Folder", "Child")

	oldParent:AddChild(child)
	expect(child.Parent).toBe(oldParent)
	expect(#oldParent:GetChildren()).toBe(1)

	-- Reparent via __newindex
	child.Parent = newParent
	expect(child.Parent).toBe(newParent)
	expect(newParent:FindFirstChild("Child")).toBe(child)
end)

test("Reparenting removes child from old parent", function()
	local oldParent = Instance.new("Folder", "OldParent")
	local newParent = Instance.new("Folder", "NewParent")
	local child = Instance.new("Folder", "Child")

	oldParent:AddChild(child)
	child.Parent = newParent

	expect(oldParent:FindFirstChild("Child")).toBeNil()
	expect(#oldParent:GetChildren()).toBe(0)
	expect(#newParent:GetChildren()).toBe(1)
end)

test("Reparenting preserves siblings in old parent", function()
	local oldParent = Instance.new("Folder", "OldParent")
	local newParent = Instance.new("Folder", "NewParent")
	local childA = Instance.new("Folder", "A")
	local childB = Instance.new("Folder", "B")
	local childC = Instance.new("Folder", "C")

	oldParent:AddChild(childA)
	oldParent:AddChild(childB)
	oldParent:AddChild(childC)

	-- Move B to new parent
	childB.Parent = newParent

	expect(#oldParent:GetChildren()).toBe(2)
	expect(oldParent:FindFirstChild("A")).toBeTruthy()
	expect(oldParent:FindFirstChild("C")).toBeTruthy()
	expect(oldParent:FindFirstChild("B")).toBeNil()
	expect(newParent:FindFirstChild("B")).toBeTruthy()
end)

test("Setting Parent to nil removes from parent", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("Folder", "Child")
	parent:AddChild(child)

	child.Parent = nil
	expect(child.Parent).toBeNil()
	expect(parent:FindFirstChild("Child")).toBeNil()
	expect(#parent:GetChildren()).toBe(0)
end)

test("Setting Parent to same parent is a no-op", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("Folder", "Child")
	parent:AddChild(child)

	-- Set to same parent
	child.Parent = parent
	expect(child.Parent).toBe(parent)
	expect(#parent:GetChildren()).toBe(1)
end)

test("Reparenting multiple children", function()
	local parentA = Instance.new("Folder", "A")
	local parentB = Instance.new("Folder", "B")

	local c1 = Instance.new("Folder", "C1")
	local c2 = Instance.new("Folder", "C2")
	local c3 = Instance.new("Folder", "C3")

	parentA:AddChild(c1)
	parentA:AddChild(c2)
	parentA:AddChild(c3)

	expect(#parentA:GetChildren()).toBe(3)
	expect(#parentB:GetChildren()).toBe(0)

	c2.Parent = parentB
	expect(#parentA:GetChildren()).toBe(2)
	expect(#parentB:GetChildren()).toBe(1)

	c1.Parent = parentB
	expect(#parentA:GetChildren()).toBe(1)
	expect(#parentB:GetChildren()).toBe(2)

	c3.Parent = parentB
	expect(#parentA:GetChildren()).toBe(0)
	expect(#parentB:GetChildren()).toBe(3)
end)

-- ═══════════════════════════════════════════════════════════════════
-- RemoveChild
-- ═══════════════════════════════════════════════════════════════════

test("RemoveChild detaches child and clears Parent", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("Folder", "Child")
	parent:AddChild(child)

	parent:RemoveChild(child)
	expect(child.Parent).toBeNil()
	expect(parent:FindFirstChild("Child")).toBeNil()
	expect(#parent:GetChildren()).toBe(0)
end)

test("RemoveChild only removes the target", function()
	local parent = Instance.new("Folder", "Parent")
	local a = Instance.new("Folder", "A")
	local b = Instance.new("Folder", "B")
	parent:AddChild(a)
	parent:AddChild(b)

	parent:RemoveChild(a)
	expect(#parent:GetChildren()).toBe(1)
	expect(parent:FindFirstChild("B")).toBeTruthy()
end)

-- ═══════════════════════════════════════════════════════════════════
-- __index: child lookup
-- ═══════════════════════════════════════════════════════════════════

test("__index resolves children by name", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("ModuleScript", "MyModule")
	parent:AddChild(child)

	-- Direct property access via __index
	expect(parent.MyModule).toBe(child)
end)

test("__index returns nil for non-existent children", function()
	local parent = Instance.new("Folder", "Parent")
	expect(parent.NonExistent).toBeNil()
end)

test("__index returns class methods before children", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("Folder", "FindFirstChild")
	parent:AddChild(child)

	-- Should return the method, not the child with that name
	expect(type(parent.FindFirstChild)).toBe("function")
end)

-- ═══════════════════════════════════════════════════════════════════
-- WaitForChild
-- ═══════════════════════════════════════════════════════════════════

test("WaitForChild returns existing child", function()
	local parent = Instance.new("Folder", "Parent")
	local child = Instance.new("Folder", "Child")
	parent:AddChild(child)

	expect(parent:WaitForChild("Child")).toBe(child)
end)

test("WaitForChild errors on missing child", function()
	local parent = Instance.new("Folder", "Parent")
	local ok = pcall(function()
		parent:WaitForChild("Missing")
	end)
	expect(ok).toBe(false)
end)

-- ═══════════════════════════════════════════════════════════════════
-- GetFullName
-- ═══════════════════════════════════════════════════════════════════

test("GetFullName builds dotted path", function()
	local root = Instance.new("Folder", "game")
	local mid = Instance.new("Folder", "ReplicatedStorage")
	local leaf = Instance.new("ModuleScript", "MyModule")
	root:AddChild(mid)
	mid:AddChild(leaf)

	expect(leaf:GetFullName()).toBe("game.ReplicatedStorage.MyModule")
end)

-- ═══════════════════════════════════════════════════════════════════
-- Deep reparenting
-- ═══════════════════════════════════════════════════════════════════

test("Deep tree reparenting works correctly", function()
	local root = Instance.new("Folder", "Root")
	local branchA = Instance.new("Folder", "BranchA")
	local branchB = Instance.new("Folder", "BranchB")
	local leaf = Instance.new("ModuleScript", "Leaf")

	root:AddChild(branchA)
	root:AddChild(branchB)
	branchA:AddChild(leaf)

	expect(leaf:GetFullName()).toBe("Root.BranchA.Leaf")

	-- Move leaf from BranchA to BranchB
	leaf.Parent = branchB

	expect(leaf:GetFullName()).toBe("Root.BranchB.Leaf")
	expect(branchA:FindFirstChild("Leaf")).toBeNil()
	expect(branchB:FindFirstChild("Leaf")).toBe(leaf)
end)

-- ═══════════════════════════════════════════════════════════════════
-- Summary
-- ═══════════════════════════════════════════════════════════════════

print("\n" .. string.rep("─", 60))
print(string.format("[instance-tests] %d passed, %d failed out of %d", passed, failed, passed + failed))

if failed > 0 then
	error("Some instance tests failed!")
end
