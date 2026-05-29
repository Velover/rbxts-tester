/// <reference types="@rbxts/types" />
import { testInit, test, expect, runTests } from "@rbxts/tester";
import { HttpService, RunService, Players, Workspace } from "@rbxts/services";

testInit(() => {
	print("[services.test] Setting up services test environment...");
});

test("HttpService: exists and has methods", () => {
	expect(typeOf(HttpService)).toBe("table");
	expect(typeOf(HttpService.JSONEncode)).toBe("function");
	expect(typeOf(HttpService.JSONDecode)).toBe("function");
	expect(typeOf(HttpService.GenerateGUID)).toBe("function");
});

test("HttpService: JSONEncode/JSONDecode roundtrip", () => {
	const data = { hello: "world", count: 42, nested: { a: true } };
	const encoded = HttpService.JSONEncode(data);
	expect(typeOf(encoded)).toBe("string");

	const decoded = HttpService.JSONDecode(encoded) as Record<string, unknown>;
	expect(decoded["hello"]).toBe("world");
	expect(decoded["count"]).toBe(42);
});

test("HttpService: GenerateGUID produces non-empty string", () => {
	const guid = HttpService.GenerateGUID();
	expect(typeOf(guid)).toBe("string");
	expect(guid.size()).toBeGreaterThan(0);
});

test("RunService: exists and is a service", () => {
	expect(typeOf(RunService)).toBe("table");
});

test("Players: exists and is a service", () => {
	expect(typeOf(Players)).toBe("table");
});

test("Workspace: exists and is a service", () => {
	expect(typeOf(Workspace)).toBe("table");
});

runTests();
