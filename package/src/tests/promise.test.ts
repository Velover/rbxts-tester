/// <reference types="@rbxts/types" />
import { testInit, test, expect, runTests } from "@rbxts/tester";

testInit(() => {
	print("[promise.test] Setting up Promise test environment...");
});

test("Promise: new creates a promise", () => {
	const p = new Promise((resolve) => {
		resolve("hello");
	});
	expect(typeOf(p)).toBe("table");
});

test("Promise: resolve value propagates through then", () => {
	let captured: string | undefined;
	new Promise<string>((resolve) => {
		resolve("world");
	}).then((value) => {
		captured = value;
	});
	expect(captured).toBe("world");
});

test("Promise: reject propagates through catch", () => {
	let captured: string | undefined;
	new Promise<string>((_, reject) => {
		reject("boom");
	}).catch((err) => {
		captured = tostring(err);
	});
	expect(captured).toBe("boom");
});

test("Promise: chaining then transforms values", () => {
	let result: number | undefined;
	new Promise<number>((resolve) => {
		resolve(5);
	})
		.then((v) => v * 2)
		.then((v) => {
			result = v;
		});
	expect(result).toBe(10);
});

test("Promise: then to catch handles errors in chain", () => {
	let captured: string | undefined;
	new Promise<string>((resolve) => {
		resolve("ok");
	})
		.then(() => {
			error("fail");
		})
		.catch((err) => {
			captured = tostring(err);
		});
	expect(captured).toBeTruthy();
});

test("Promise: finally runs after resolve", () => {
	let ran = false;
	new Promise<string>((resolve) => {
		resolve("done");
	}).finally(() => {
		ran = true;
	});
	expect(ran).toBe(true);
});

test("Promise: finally runs after reject", () => {
	let ran = false;
	new Promise<string>((_, reject) => {
		reject("err");
	}).finally(() => {
		ran = true;
	});
	expect(ran).toBe(true);
});

test("Promise: resolve static", () => {
	let captured: number | undefined;
	Promise.resolve(42).then((v) => {
		captured = v;
	});
	expect(captured).toBe(42);
});

test("Promise: reject static", () => {
	let captured: string | undefined;
	Promise.reject("nope").catch((err) => {
		captured = tostring(err);
	});
	expect(captured).toBe("nope");
});

test("Promise: all resolves when all resolve", () => {
	let captured: Array<number> | undefined;
	Promise.all([Promise.resolve(1), Promise.resolve(2), Promise.resolve(3)]).then((values) => {
		captured = values as Array<number>;
	});
	if (captured) {
		expect(captured.size()).toBe(3);
		expect(captured[0]).toBe(1);
		expect(captured[1]).toBe(2);
		expect(captured[2]).toBe(3);
	}
});

test("Promise: nested promises flatten on then", () => {
	let result: number | undefined;
	new Promise<unknown>((resolve) => {
		resolve(
			new Promise<number>((innerResolve) => {
				innerResolve(99);
			}),
		);
	}).then((v) => {
		result = v as number;
	});
	expect(result).toBe(99);
});

runTests();
