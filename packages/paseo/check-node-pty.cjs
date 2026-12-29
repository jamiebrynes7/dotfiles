// Usage: node check-node-pty.cjs <paseo root>
// Fails unless <paseo root> ships a node-pty addon that loads and, on macOS, the
// executable spawn-helper beside it.
const { accessSync, constants, realpathSync } = require("node:fs");
const { createRequire } = require("node:module");
const path = require("node:path");

const root = realpathSync(process.argv[2]);
const terminalModule = path.join(root, "packages/server/dist/server/terminal/terminal.js");
const terminalRequire = createRequire(terminalModule);

const loader = realpathSync(terminalRequire.resolve("node-pty/lib/utils"));
if (!loader.startsWith(root + path.sep)) {
  throw new Error(`node-pty resolved outside the package: ${loader}`);
}

// Throws if there is no addon for this platform, or if it does not load.
const { dir } = terminalRequire(loader).loadNativeModule("pty");
const addonDir = path.resolve(path.dirname(loader), dir);

if (process.platform === "darwin") {
  accessSync(path.join(addonDir, "spawn-helper"), constants.X_OK);
}

console.log(`node-pty addon loads from ${path.relative(root, addonDir)}`);
