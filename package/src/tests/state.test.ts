/// <reference types="@rbxts/types" />
import { testInit, test, expect, runTests } from "@rbxts/tester";
import { Blackboard } from "@rbxts/state-management";

testInit(() => {
	print("[state.test] Setting up state-management test environment...");
});

test("Blackboard: can create instance", () => {
	const bb = new Blackboard({ health: 100, name: "Player" });
	expect(typeOf(bb)).toBe("table");
});

test("Blackboard: Set and Get values", () => {
	const bb = new Blackboard({ health: 100 });
	bb.Set("health", 50);
	expect(bb.Get("health")).toBe(50);
});

test("Blackboard: initial data preserved", () => {
	const bb = new Blackboard({ a: 1, b: 2, c: 3 });
	expect(bb.Get("a")).toBe(1);
	expect(bb.Get("b")).toBe(2);
	expect(bb.Get("c")).toBe(3);
});

test("Blackboard: SetWild and GetWild", () => {
	const bb = new Blackboard({ health: 100 });
	bb.SetWild("customKey", 999);
	expect(bb.GetWild("customKey")).toBe(999);
});

runTests();
