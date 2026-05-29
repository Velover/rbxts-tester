#!/usr/bin/env node
// rbxts-tester — CLI wrapper that invokes the bundled Lune binary with the test runner.
// Usage: npx rbxts-tester <project-dir> [-- ...lune-args]

const { spawnSync } = require("child_process");
const path = require("path");
const fs = require("fs");

// ── Platform / arch detection ────────────────────────────────────────────────

const platform = process.platform;   // "win32" | "darwin" | "linux"
const arch = process.arch;           // "x64" | "arm64"

const platformMap = {
  win32:  "windows",
  darwin: "macos",
  linux:  "linux",
};

const archMap = {
  x64:  "x86_64",
  arm64: "aarch64",
};

const plat = platformMap[platform];
const cpu  = archMap[arch];

if (!plat || !cpu) {
  console.error(`rbxts-tester: unsupported platform ${platform}-${arch}`);
  process.exit(1);
}

const platformDir = `${plat}-${cpu}`;

// ── Locate the Lune binary ──────────────────────────────────────────────────

const vendorDir = path.join(__dirname, "..", "vendor", "lune", platformDir);
const ext = platform === "win32" ? ".exe" : "";
const luneBin = path.join(vendorDir, `lune${ext}`);

if (!fs.existsSync(luneBin)) {
  console.error(`rbxts-tester: Lune binary not found at ${luneBin}`);
  console.error(`  Expected platform: ${platformDir}`);
  process.exit(1);
}

// ── Make binary executable on Unix ───────────────────────────────────────────

try {
  fs.chmodSync(luneBin, 0o755);
} catch (_) {
  // ignore on Windows
}

// ── Resolve runner script path ──────────────────────────────────────────────

const runnerScript = path.join(__dirname, "..", "runner", "cli.luau");

if (!fs.existsSync(runnerScript)) {
  console.error(`rbxts-tester: runner script not found at ${runnerScript}`);
  process.exit(1);
}

// ── Resolve the project directory ───────────────────────────────────────────

const args = process.argv.slice(2);

// If no args, default to current directory
if (args.length === 0) {
  args.push(".");
}

// Resolve the first arg (project dir) to absolute path
const projectDir = path.resolve(args[0]);
args[0] = projectDir;

// ── Spawn Lune ──────────────────────────────────────────────────────────────

// Set CWD to the runner directory so test-runner.luau can find integration/
const runnerDir = path.join(__dirname, "..", "runner");

const result = spawnSync(luneBin, ["run", runnerScript, ...args], {
  stdio: "inherit",
  cwd: runnerDir,
});

process.exit(result.status ?? 1);
