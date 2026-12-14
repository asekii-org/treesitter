// editors/vscode/scripts/package.js
const fs = require("fs");
const path = require("path");
const { spawnSync } = require("child_process");

const args = process.argv.slice(2);
const manifest = require("../package.json");
const binary = process.env.TREESITTER_LSP_BINARY;
const targetIndex = args.indexOf("--target");
const target = targetIndex >= 0 ? args[targetIndex + 1] : undefined;
const outIndex = args.indexOf("--out");
if (binary && !target) throw new Error("--target is required with TREESITTER_LSP_BINARY");
let staged = false;
if (binary) {
  const destination = path.join("bin", target.startsWith("win32-") ? "treesitter-lsp.exe" : "treesitter-lsp");
  fs.mkdirSync(path.dirname(destination), { recursive: true });
  fs.copyFileSync(binary, destination);
  const prefix = `${path.basename(binary).replace(/\.exe$/i, "")}-`;
  for (const file of fs.readdirSync(path.dirname(binary))) {
    if (!/\.(dll|dylib|so(?:\.\d+)*)$/.test(file)) continue;
    const name = file.startsWith(prefix) ? file.slice(prefix.length) : file;
    fs.copyFileSync(path.join(path.dirname(binary), file), path.join("bin", name));
  }
  if (!target.startsWith("win32-")) fs.chmodSync(destination, 0o755);
  staged = true;
}
const output = outIndex >= 0 ? args[outIndex + 1] : path.join("..", `treesitter-lsp-${manifest.version}${target ? `-${target}` : ""}.vsix`);
const executable = path.join("node_modules", ".bin", process.platform === "win32" ? "vsce.cmd" : "vsce");
try {
  const result = spawnSync(executable, ["package", "--no-dependencies", ...(target ? ["--target", target] : []), "--out", output], {
    stdio: "inherit",
    shell: process.platform === "win32",
  });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exitCode = result.status || 1;
} finally {
  if (staged) fs.rmSync("bin", { recursive: true, force: true });
}
