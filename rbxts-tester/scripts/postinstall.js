#!/usr/bin/env node
// postinstall — chmod +x on Lune binaries for Unix platforms

const fs = require("fs");
const path = require("path");

const vendorDir = path.join(__dirname, "..", "vendor", "lune");

const unixPlatforms = [
  "linux-x86_64",
  "linux-aarch64",
  "macos-x86_64",
  "macos-aarch64",
];

for (const plat of unixPlatforms) {
  const binPath = path.join(vendorDir, plat, "lune");
  try {
    fs.chmodSync(binPath, 0o755);
  } catch (_) {
    // file may not exist on Windows installs — that's fine
  }
}
