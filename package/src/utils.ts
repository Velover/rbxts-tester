// utils.ts — Utility functions to demonstrate imports and testability

export function add(a: number, b: number): number {
	return a + b;
}

export function multiply(a: number, b: number): number {
	return a * b;
}

export function factorial(n: number): number {
	if (n < 0) {
		error("factorial: n must be non-negative");
	}
	if (n <= 1) {
		return 1;
	}
	let result = 1;
	for (let i = 2; i <= n; i++) {
		result *= i;
	}
	return result;
}

export function fibonacci(n: number): number {
	if (n < 0) {
		error("fibonacci: n must be non-negative");
	}
	if (n <= 1) {
		return n;
	}
	let a = 0;
	let b = 1;
	for (let i = 2; i <= n; i++) {
		const temp = a + b;
		a = b;
		b = temp;
	}
	return b;
}

export function isPrime(n: number): boolean {
	if (n < 2) return false;
	if (n === 2) return true;
	if (n % 2 === 0) return false;
	for (let i = 3; i * i <= n; i += 2) {
		if (n % i === 0) return false;
	}
	return true;
}

export function clamp(value: number, min: number, max: number): number {
	return math.max(min, math.min(max, value));
}

export function lerp(a: number, b: number, t: number): number {
	return a + (b - a) * t;
}

export function reverseString(s: string): string {
	let result = "";
	for (let i = s.size() - 1; i >= 0; i--) {
		result += s.sub(i + 1, i + 1);
	}
	return result;
}

export function sum(arr: number[]): number {
	let total = 0;
	for (const v of arr) {
		total += v;
	}
	return total;
}

export function unique<T extends defined>(arr: T[]): T[] {
	const seen = new Map<T, boolean>();
	const result: T[] = [];
	for (const v of arr) {
		if (!seen.get(v)) {
			seen.set(v, true);
			result.push(v);
		}
	}
	return result;
}
