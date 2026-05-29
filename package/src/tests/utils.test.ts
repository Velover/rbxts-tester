// utils.test.ts — Tests for string/array utility functions
import { testInit, test, expect, runTests, it } from "../test";
import { reverseString, sum, unique } from "../utils";

// testInit only runs when _G.test_env === true
testInit(() => {
	print("[utils.test] Setting up utils test environment...");
	(_G as Record<string, unknown>)["utils_debug"] = true;
});

// ── String utilities ────────────────────────────────────────────────────────

it("reverseString: basic", () => {
	expect(reverseString("hello")).toBe("olleh");
	expect(reverseString("abc")).toBe("cba");
	expect(reverseString("a")).toBe("a");
	expect(reverseString("")).toBe("");
});

it("reverseString: palindrome", () => {
	expect(reverseString("racecar")).toBe("racecar");
	expect(reverseString("madam")).toBe("madam");
});

// ── Array utilities ─────────────────────────────────────────────────────────

it("sum: array of numbers", () => {
	expect(sum([1, 2, 3, 4, 5])).toBe(15);
	expect(sum([0])).toBe(0);
	expect(sum([])).toBe(0);
	expect(sum([-1, 1])).toBe(0);
	expect(sum([10, 20, 30])).toBe(60);
});

it("unique: removes duplicates", () => {
	const result = unique([1, 2, 2, 3, 3, 3, 4]);
	expect(result).toHaveLength(4);
	expect(result[0]).toBe(1);
	expect(result[1]).toBe(2);
	expect(result[2]).toBe(3);
	expect(result[3]).toBe(4);
});

it("unique: already unique", () => {
	const result = unique([1, 2, 3]);
	expect(result).toHaveLength(3);
});

it("unique: empty array", () => {
	const result = unique([] as number[]);
	expect(result).toHaveLength(0);
});

// ── Type checks ─────────────────────────────────────────────────────────────

test("expect: type checks", () => {
	expect(42).toBeType("number");
	expect("hello").toBeType("string");
	expect(true).toBeType("boolean");
	expect([]).toBeType("table");
	expect(undefined).toBeType("nil");
});

test("expect: string containment", () => {
	expect("hello world").toContainSubstring("world");
	expect("hello world").toContainSubstring("hello");
	expect("hello world").toContainSubstring("o w");
});

// ── _G state from testInit ──────────────────────────────────────────────────

test("testInit: _G state was set", () => {
	// This verifies that testInit ran before tests
	expect((_G as Record<string, unknown>)["utils_debug"]).toBeTruthy();
});

// ── Run all tests ───────────────────────────────────────────────────────────
runTests();
