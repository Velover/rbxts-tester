/// <reference types="@rbxts/types" />
import { testInit, test, expect, runTests } from "@rbxts/tester";
import { atom, computed, subscribe, batch, peek, isAtom } from "@rbxts/charm";

testInit(() => {
	print("[charm.test] Setting up charm test environment...");
});

// ═══════════════════════════════════════════════════════════════
// atom
// ═══════════════════════════════════════════════════════════════

test("atom: creates with initial value", () => {
	const count = atom(0);
	expect(count()).toBe(0);
});

test("atom: updates with direct value", () => {
	const name = atom("hello");
	expect(name()).toBe("hello");
	name("world");
	expect(name()).toBe("world");
});

test("atom: updates with function", () => {
	const count = atom(10);
	count((prev) => prev + 5);
	expect(count()).toBe(15);
});

test("atom: isAtom identifies atoms", () => {
	const a = atom(1);
	expect(isAtom(a)).toBe(true);
	expect(isAtom(42)).toBe(false);
	expect(isAtom("hello")).toBe(false);
	expect(isAtom(undefined)).toBe(false);
});

// ═══════════════════════════════════════════════════════════════
// computed
// ═══════════════════════════════════════════════════════════════

test("computed: derives value from atom", () => {
	const count = atom(5);
	const doubled = computed(() => count() * 2);
	expect(doubled()).toBe(10);
});

test("computed: updates when dependency changes", () => {
	const count = atom(1);
	const doubled = computed(() => count() * 2);
	expect(doubled()).toBe(2);
	count(3);
	expect(doubled()).toBe(6);
});

test("computed: chains multiple computed values", () => {
	const base = atom(2);
	const doubled = computed(() => base() * 2);
	const quadrupled = computed(() => doubled() * 2);
	expect(quadrupled()).toBe(8);
	base(3);
	expect(quadrupled()).toBe(12);
});

// ═══════════════════════════════════════════════════════════════
// subscribe
// ═══════════════════════════════════════════════════════════════

test("subscribe: fires on atom change", () => {
	const count = atom(0);
	let notified = 0;
	subscribe(count, () => {
		notified++;
	});
	count(1);
	expect(notified).toBe(1);
});

test("subscribe: receives current and previous value", () => {
	const count = atom(10);
	let prevVal: number | undefined;
	let currVal: number | undefined;
	subscribe(count, (state, prev) => {
		currVal = state;
		prevVal = prev;
	});
	count(20);
	expect(currVal).toBe(20);
	expect(prevVal).toBe(10);
});

test("subscribe: cleanup stops notifications", () => {
	const count = atom(0);
	let notified = 0;
	const cleanup = subscribe(count, () => {
		notified++;
	});
	count(1);
	expect(notified).toBe(1);
	cleanup();
	count(2);
	expect(notified).toBe(1); // Should NOT have increased
});

// ═══════════════════════════════════════════════════════════════
// batch
// ═══════════════════════════════════════════════════════════════

test("batch: batches multiple updates", () => {
	const a = atom(0);
	const b = atom(0);
	let notifyCount = 0;
	subscribe(a, () => {
		notifyCount++;
	});
	subscribe(b, () => {
		notifyCount++;
	});
	batch(() => {
		a(1);
		b(1);
	});
	// Should fire once per subscriber, not per intermediate change
	expect(notifyCount).toBe(2);
	expect(a()).toBe(1);
	expect(b()).toBe(1);
});

// ═══════════════════════════════════════════════════════════════
// peek
// ═══════════════════════════════════════════════════════════════

test("peek: reads atom without subscribing", () => {
	const count = atom(42);
	const val = peek(count);
	expect(val).toBe(42);
});

// ═══════════════════════════════════════════════════════════════
// Complex integration
// ═══════════════════════════════════════════════════════════════

test("integration: atom + computed + subscribe chain", () => {
	const firstName = atom("John");
	const lastName = atom("Doe");
	const fullName = computed(() => `${firstName()} ${lastName()}`);

	let capturedName: string | undefined;
	subscribe(fullName, (name) => {
		capturedName = name;
	});

	expect(fullName()).toBe("John Doe");

	firstName("Jane");
	expect(fullName()).toBe("Jane Doe");
	expect(capturedName).toBe("Jane Doe");

	lastName("Smith");
	expect(fullName()).toBe("Jane Smith");
	expect(capturedName).toBe("Jane Smith");
});

runTests();
