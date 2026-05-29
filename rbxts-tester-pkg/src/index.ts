// @rbxts/tester — Minimal jest-like test framework for roblox-ts
// Only runs when _G.test_env === true (injected by the runner)

const _g = _G as Record<string, unknown>;

interface TestCase {
	name: string;
	fn: () => void;
}

const tests: Array<TestCase> = [];
let initFn: (() => void) | undefined;
let currentBeforeEach: (() => void) | undefined;
let currentAfterEach: (() => void) | undefined;

/**
 * Register a setup function that runs ONLY when test env is active.
 * Call at the top level of your test file.
 */
export function testInit(fn: () => void) {
	if ((_g as { test_env?: boolean }).test_env === true) {
		initFn = fn;
	}
}

/**
 * Register a beforeEach hook.
 */
export function beforeEach(fn: () => void) {
	if ((_g as { test_env?: boolean }).test_env === true) {
		currentBeforeEach = fn;
	}
}

/**
 * Register an afterEach hook.
 */
export function afterEach(fn: () => void) {
	if ((_g as { test_env?: boolean }).test_env === true) {
		currentAfterEach = fn;
	}
}

/**
 * Register a test case. Only registered when test env is active.
 */
export function test(name: string, fn: () => void) {
	if ((_g as { test_env?: boolean }).test_env === true) {
		tests.push({ name, fn });
	}
}

/**
 * Alias for test().
 */
export const it = test;

/**
 * Expect function for assertions.
 */
export function expect<T>(value: T) {
	return {
		toBe(expected: T) {
			if (value !== expected) {
				error(`Expected ${tostring(expected)} but got ${tostring(value)}`, 2);
			}
		},
		toEqual(expected: T) {
			if (type(value) === "table" && type(expected) === "table") {
				const v = value as Record<string, unknown>;
				const e = expected as Record<string, unknown>;
				for (const [k, ev] of pairs(e)) {
					if (v[k] !== ev) {
						error(`Expected field "${k}" to be ${tostring(ev)} but got ${tostring(v[k])}`, 2);
					}
				}
				for (const [k] of pairs(v)) {
					if (e[k] === undefined) {
						error(`Unexpected extra field "${k}" in value`, 2);
					}
				}
			} else if (value !== expected) {
				error(`Expected ${tostring(expected)} but got ${tostring(value)}`, 2);
			}
		},
		toBeTruthy() {
			if (!(value !== 0 && value === (value as unknown as number) && value !== ("" as unknown as T) && value)) {
				error(`Expected truthy but got ${tostring(value)}`, 2);
			}
		},
		toBeFalsy() {
			if (value !== 0 && value === (value as unknown as number) && value !== ("" as unknown as T) && value) {
				error(`Expected falsy but got ${tostring(value)}`, 2);
			}
		},
		toBeNil() {
			if (value !== undefined) {
				error(`Expected nil but got ${tostring(value)}`, 2);
			}
		},
		never: {
			toBe(expected: T) {
				if (value === expected) {
					error(`Expected not ${tostring(expected)} but got ${tostring(value)}`, 2);
				}
			},
			toEqual(expected: T) {
				if (type(value) === "table" && type(expected) === "table") {
					const v = value as Record<string, unknown>;
					const e = expected as Record<string, unknown>;
					let equal = true;
					for (const [k, ev] of pairs(e)) {
						if (v[k] !== ev) {
							equal = false;
							break;
						}
					}
					if (equal) {
						for (const [k] of pairs(v)) {
							if (e[k] === undefined) {
								equal = false;
								break;
							}
						}
					}
					if (equal) {
						error(`Expected values to not be equal`, 2);
					}
				} else if (value === expected) {
					error(`Expected not ${tostring(expected)} but got ${tostring(value)}`, 2);
				}
			},
			toBeTruthy() {
				if (value !== 0 && value === (value as unknown as number) && value !== ("" as unknown as T) && value) {
					error(`Expected falsy but got ${tostring(value)}`, 2);
				}
			},
			toBeFalsy() {
				if (
					!(value !== 0 && value === (value as unknown as number) && value !== ("" as unknown as T) && value)
				) {
					error(`Expected truthy but got ${tostring(value)}`, 2);
				}
			},
			toBeNil() {
				if (value === undefined) {
					error(`Expected not nil but got nil`, 2);
				}
			},
		},
		unreachable() {
			error(`Expected never reached but got: ${tostring(value)}`, 2);
		},
		toThrow() {
			if (type(value) !== "function") {
				error(`Expected a function but got ${type(value)}`, 2);
			}
			const [ok] = pcall(value as () => void);
			if (ok) {
				error(`Expected function to throw an error, but it didn't`, 2);
			}
		},
		toBeGreaterThan(expected: number) {
			if (type(value) !== "number" || (value as unknown as number) <= expected) {
				error(`Expected ${tostring(value)} > ${tostring(expected)}`, 2);
			}
		},
		toBeLessThan(expected: number) {
			if (type(value) !== "number" || (value as unknown as number) >= expected) {
				error(`Expected ${tostring(value)} < ${tostring(expected)}`, 2);
			}
		},
		toBeGreaterThanOrEqual(expected: number) {
			if (type(value) !== "number" || (value as unknown as number) < expected) {
				error(`Expected ${tostring(value)} >= ${tostring(expected)}`, 2);
			}
		},
		toBeLessThanOrEqual(expected: number) {
			if (type(value) !== "number" || (value as unknown as number) > expected) {
				error(`Expected ${tostring(value)} <= ${tostring(expected)}`, 2);
			}
		},
		toContainSubstring(sub: string) {
			if (type(value) !== "string" || !(value as unknown as string).find(sub)) {
				error(`Expected string containing "${sub}" but got ${tostring(value)}`, 2);
			}
		},
		toHaveLength(expected: number) {
			if (type(value) === "table") {
				const len = (value as unknown as Array<unknown>).size();
				if (len !== expected) {
					error(`Expected length ${expected} but got ${len}`, 2);
				}
			} else if (type(value) === "string") {
				const len = (value as unknown as string).size();
				if (len !== expected) {
					error(`Expected length ${expected} but got ${len}`, 2);
				}
			} else {
				error(`Cannot check length of ${type(value)}`, 2);
			}
		},
		toBeType(t: string) {
			if (type(value) !== t) {
				error(`Expected type "${t}" but got "${type(value)}"`, 2);
			}
		},
	};
}

/**
 * Run all registered tests. Call at the end of your test file.
 * Only runs when test env is active.
 */
export function runTests() {
	if ((_g as { test_env?: boolean }).test_env !== true) {
		return;
	}

	print("\n[tests] Running tests...");

	if (initFn) {
		print("[tests] Executing testInit...");
		initFn();
	}

	let passed = 0;
	let failed = 0;
	const failures: string[] = [];

	for (const t of tests) {
		if (currentBeforeEach) {
			currentBeforeEach();
		}

		const [ok, err] = pcall(t.fn);
		if (ok) {
			print(`  ✓ ${t.name}`);
			passed++;
		} else {
			warn(`  ✗ ${t.name}: ${err}`);
			failures.push(t.name);
			failed++;
		}

		if (currentAfterEach) {
			currentAfterEach();
		}
	}

	print(`\n[tests] Results: ${passed} passed, ${failed} failed`);

	if (failed > 0) {
		for (const f of failures) {
			warn(`  FAILED: ${f}`);
		}
		error(`${failed} test(s) failed`);
	}
}
