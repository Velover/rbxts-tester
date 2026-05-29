/// <reference types="@rbxts/types" />

import { test, expect, testInit, runTests } from "@rbxts/tester";
import { ApiDumpConstants, CompressAndEncode, DecodeAndDecompress, RoundTrip } from "@rbxts/api-dump-fetcher";

testInit(() => {
	print("[api-dump.test] Testing dependency chain: base64 + zlib via api-dump-fetcher...");
});

test("should resolve all dependencies (@rbxts/zlib, @rbxts/base64)", () => {
	// If we got here, the import chain succeeded — api-dump-fetcher loaded
	// its deps (@rbxts/zlib, @rbxts/base64)
	expect(ApiDumpConstants).toBeTruthy();
});

test("should have ApiDumpConstants with ROOT_SUPER_CLASS", () => {
	expect(ApiDumpConstants.ROOT_SUPER_CLASS).toBe("<<<ROOT>>>");
});

test("should export CompressAndEncode function", () => {
	expect(typeOf(CompressAndEncode)).toBe("function");
});

test("should export DecodeAndDecompress function", () => {
	expect(typeOf(DecodeAndDecompress)).toBe("function");
});

test("should export RoundTrip function", () => {
	expect(typeOf(RoundTrip)).toBe("function");
});

test("CompressAndEncode returns a string", () => {
	const encoded = CompressAndEncode("hello world");
	expect(typeOf(encoded)).toBe("string");
});

test("RoundTrip preserves original text", () => {
	const original = "This is a test of the zlib + base64 dependency chain!";
	const result = RoundTrip(original);
	expect(result).toBe(original);
});

test("RoundTrip works with empty string", () => {
	const result = RoundTrip("");
	expect(result).toBe("");
});

test("RoundTrip works with large data", () => {
	const large = string.rep("abc123", 1000);
	const result = RoundTrip(large);
	expect(result).toBe(large);
});

runTests();
