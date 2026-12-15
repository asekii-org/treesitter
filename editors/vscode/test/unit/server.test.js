const test = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const manifest = require("../../package.json");
const { DEFAULT_INDEX, target, executable, compatible, verify, fetch, resolveServer } = require("../../server");

test("maps supported editor targets", () => {
  assert.equal(target("linux", "x64"), "linux-x64");
  assert.equal(target("darwin", "arm64"), "darwin-arm64");
  assert.equal(executable("win32-arm64"), "treesitter-lsp.exe");
  assert.throws(() => target("freebsd", "x64"), /Unsupported platform/);
});

test("uses the matching release and enforces its compatibility range", () => {
  assert.ok(DEFAULT_INDEX.includes(`/v${manifest.version}/`));
  const [major, minor] = manifest.version.split(".").map(Number);
  assert.equal(compatible(`${major}.${minor}.0`), true);
  assert.equal(compatible(`${major}.${minor}.99`), true);
  assert.equal(compatible(`${major}.${minor + 1}.0`), false);
  assert.equal(compatible(`${major}.${minor - 1}.9`), false);
  assert.equal(compatible("not-a-version"), false);
});

test("verifies artifact size and SHA-256", () => {
  const data = Buffer.from("server");
  const artifact = { size: data.length, sha256: crypto.createHash("sha256").update(data).digest("hex") };
  assert.doesNotThrow(() => verify(data, artifact, "server"));
  assert.throws(() => verify(Buffer.from("other"), artifact, "server"), /bytes/);
  assert.throws(() => verify(data, { ...artifact, sha256: "0".repeat(64) }, "server"), /checksum/);
  assert.throws(() => verify(data, { ...artifact, sha256: "untrusted" }, "server"), /SHA-256/);
});

test("downloads a server and its verified runtime libraries", async () => {
  const Module = require("node:module");
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "treesitter-server-install-test-"));
  const originalLoad = Module._load;
  const server = Buffer.from("server executable");
  const library = Buffer.from("runtime library");
  const artifact = (name, data) => ({ url: name, size: data.length, sha256: crypto.createHash("sha256").update(data).digest("hex") });
  try {
    fs.writeFileSync(path.join(directory, "server"), server);
    fs.writeFileSync(path.join(directory, "libtest.dylib"), library);
    const index = path.join(directory, "servers.json");
    fs.writeFileSync(index, JSON.stringify({ schema: 1, version: manifest.version, targets: {
      [target()]: { ...artifact("server", server), libraries: [{ name: "libtest.dylib", ...artifact("libtest.dylib", library) }] },
    } }));
    Module._load = function(request, parent, isMain) {
      if (request === "vscode") return { workspace: { getConfiguration: () => ({ get: (key, fallback) => key === "serverIndex" ? pathToFileURL(index).toString() : fallback }) } };
      return originalLoad.call(this, request, parent, isMain);
    };
    const context = { asAbsolutePath: (name) => path.join(directory, "extension", name), globalStorageUri: { fsPath: path.join(directory, "storage") } };
    const resolved = await resolveServer(context, { appendLine: () => {} });
    assert.equal(fs.readFileSync(resolved).toString(), server.toString());
    assert.equal(fs.readFileSync(path.join(path.dirname(resolved), "libtest.dylib")).toString(), library.toString());
    assert.equal(await resolveServer(context, { appendLine: () => {} }), resolved);
  } finally {
    Module._load = originalLoad;
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

test("reads local file URLs for reproducible installation tests", async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "treesitter-server-test-"));
  try {
    const file = path.join(directory, "artifact");
    fs.writeFileSync(file, "verified");
    assert.equal((await fetch(pathToFileURL(file).toString())).toString(), "verified");
    await assert.rejects(fetch(file), /HTTPS/);
  } finally {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});
