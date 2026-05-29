// math.test.ts — Tests for math utility functions

import { testInit, test, expect, runTests, beforeEach } from "@rbxts/tester";
import { add, multiply, factorial, fibonacci, isPrime, clamp, lerp } from "../utils";

// testInit only runs when _G.test_env === true
testInit(() => {
	print("[math.test] Setting up math test environment...");
	(_G as Record<string, unknown>).math_debug = true;
});

beforeEach(() => {
	// Reset any per-test state if needed
});

// ── Basic arithmetic ────────────────────────────────────────────────────────
test("add: positive numbers", () => {
	expect(add(2, 3)).toBe(5);
	expect(add(0, 0)).toBe(0);
	expect(add(100, 200)).toBe(300);
});

test("add: negative numbers", () => {
	expect(add(-1, -1)).toBe(-2);
	expect(add(-5, 5)).toBe(0);
});

test("multiply: basic", () => {
	expect(multiply(3, 4)).toBe(12);
	expect(multiply(0, 100)).toBe(0);
	expect(multiply(-2, 3)).toBe(-6);
	expect(multiply(-2, -3)).toBe(6);
});

// ── Factorial ───────────────────────────────────────────────────────────────
test("factorial: small values", () => {
	expect(factorial(0)).toBe(1);
	expect(factorial(1)).toBe(1);
	expect(factorial(5)).toBe(120);
	expect(factorial(10)).toBe(3628800);
});

test("factorial: errors on negative", () => {
	expect(() => {
		return factorial(-1);
	}).toThrow();
});

// ── Fibonacci ───────────────────────────────────────────────────────────────
test("fibonacci: sequence", () => {
	expect(fibonacci(0)).toBe(0);
	expect(fibonacci(1)).toBe(1);
	expect(fibonacci(2)).toBe(1);
	expect(fibonacci(3)).toBe(2);
	expect(fibonacci(10)).toBe(55);
	expect(fibonacci(20)).toBe(6765);
});

// ── Prime checking ──────────────────────────────────────────────────────────
test("isPrime: known primes", () => {
	expect(isPrime(2)).toBeTruthy();
	expect(isPrime(3)).toBeTruthy();
	expect(isPrime(5)).toBeTruthy();
	expect(isPrime(7)).toBeTruthy();
	expect(isPrime(11)).toBeTruthy();
	expect(isPrime(13)).toBeTruthy();
	expect(isPrime(97)).toBeTruthy();
});

test("isPrime: non-primes", () => {
	expect(isPrime(0)).toBeFalsy();
	expect(isPrime(1)).toBeFalsy();
	expect(isPrime(4)).toBeFalsy();
	expect(isPrime(9)).toBeFalsy();
	expect(isPrime(100)).toBeFalsy();
	expect(isPrime(-5)).toBeFalsy();
});

// ── Clamp & Lerp ────────────────────────────────────────────────────────────
test("clamp: range enforcement", () => {
	expect(clamp(5, 0, 10)).toBe(5);
	expect(clamp(-5, 0, 10)).toBe(0);
	expect(clamp(15, 0, 10)).toBe(10);
	expect(clamp(0, 0, 10)).toBe(0);
	expect(clamp(10, 0, 10)).toBe(10);
});

test("lerp: interpolation", () => {
	expect(lerp(0, 10, 0)).toBe(0);
	expect(lerp(0, 10, 1)).toBe(10);
	expect(lerp(0, 10, 0.5)).toBe(5);
	expect(math.abs(lerp(10, 20, 0.25) - 12.5) < 0.001).toBeTruthy();
});

// ── Run all tests ───────────────────────────────────────────────────────────
runTests();
