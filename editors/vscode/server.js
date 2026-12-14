// editors/vscode/server.js
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const https = require("https");

const CLIENT_VERSION = require("./package.json").version;
const DEFAULT_INDEX = `https://github.com/asekii-org/treesitter/releases/download/v${CLIENT_VERSION}/servers.json`;
const versionParts = CLIENT_VERSION.split(".").map(Number);
const SERVER_RANGE = `>=${versionParts[0]}.${versionParts[1]}.0 <${versionParts[0]}.${versionParts[1] + 1}.0`;

function target(platform = process.platform, arch = process.arch) {
  const os = { linux: "linux", darwin: "darwin", win32: "win32" }[platform];
  const cpu = { x64: "x64", arm64: "arm64" }[arch];
  if (!os || !cpu) throw new Error(`Unsupported platform: ${platform}-${arch}`);
  return `${os}-${cpu}`;
}

function executable(name = target()) {
  return name.startsWith("win32-") ? "treesitter-lsp.exe" : "treesitter-lsp";
}

function fetch(url, redirects = 0) {
  return new Promise((resolve, reject) => {
    if (redirects > 5) return reject(new Error("Too many redirects"));
    if (url.startsWith("file://")) {
      fs.readFile(new URL(url), (error, data) => error ? reject(error) : resolve(data));
      return;
    }
    if (!url.startsWith("https://")) return reject(new Error(`Refusing non-HTTPS download: ${url}`));
    https.get(url, { headers: { "User-Agent": "treesitter-lsp-vscode" } }, (response) => {
      if (response.statusCode >= 300 && response.statusCode < 400 && response.headers.location) {
        response.resume();
        resolve(fetch(new URL(response.headers.location, url).toString(), redirects + 1));
        return;
      }
      if (response.statusCode !== 200) {
        response.resume();
        reject(new Error(`Download failed (${response.statusCode}): ${url}`));
        return;
      }
      const chunks = [];
      response.on("data", (chunk) => chunks.push(chunk));
      response.on("end", () => resolve(Buffer.concat(chunks)));
      response.on("error", reject);
    }).on("error", reject);
  });
}

function compatible(version, range = SERVER_RANGE) {
  const parts = version.split(".").map(Number);
  if (parts.length !== 3 || parts.some((part) => !Number.isInteger(part))) return false;
  const compare = (other) => {
    const values = other.split(".").map(Number);
    for (let index = 0; index < 3; index += 1) {
      if (parts[index] !== values[index]) return parts[index] - values[index];
    }
    return 0;
  };
  return range.split(/\s+/).every((constraint) => {
    const match = /^(>=|<=|>|<)(\d+\.\d+\.\d+)$/.exec(constraint);
    if (!match) return false;
    const result = compare(match[2]);
    return match[1] === ">=" ? result >= 0 : match[1] === "<=" ? result <= 0 :
      match[1] === ">" ? result > 0 : result < 0;
  });
}

function verify(data, artifact, description) {
  if (!artifact || typeof artifact.sha256 !== "string" || !/^[0-9a-f]{64}$/i.test(artifact.sha256)) {
    throw new Error(`No valid SHA-256 for ${description}`);
  }
  if (data.length !== artifact.size) throw new Error(`${description} has ${data.length} bytes; expected ${artifact.size}`);
  const actual = crypto.createHash("sha256").update(data).digest("hex");
  if (actual !== artifact.sha256.toLowerCase()) throw new Error(`${description} checksum mismatch`);
}

function downloadUrl(value, indexUrl) {
  const artifactUrl = value || "";
  if (!artifactUrl.startsWith("https://") && !indexUrl.startsWith("file://")) {
    throw new Error("Server artifacts must use HTTPS");
  }
  return new URL(artifactUrl, indexUrl).toString();
}

async function writeAtomic(destination, data) {
  const temporary = `${destination}.${process.pid}.tmp`;
  try {
    await fs.promises.writeFile(temporary, data, { mode: 0o700 });
    if (process.platform !== "win32") await fs.promises.chmod(temporary, 0o700);
    await fs.promises.rename(temporary, destination);
  } finally {
    await fs.promises.rm(temporary, { force: true });
  }
}

function libraries(artifact) {
  if (artifact.libraries === undefined) return [];
  if (!Array.isArray(artifact.libraries)) throw new Error("Invalid server runtime library index");
  return artifact.libraries.map((library) => {
    if (!library || typeof library.name !== "string" || path.basename(library.name) !== library.name ||
        !/\.(dylib|dll)$/.test(library.name)) throw new Error("Invalid server runtime library name");
    return library;
  });
}

async function resolveServer(context, output) {
  const config = require("vscode").workspace.getConfiguration("treesitterLsp");
  const override = config.get("path", "").trim();
  if (override) return override;
  const bundled = context.asAbsolutePath(path.join("bin", executable()));
  if (fs.existsSync(bundled)) return bundled;

  const platform = target();
  const indexUrl = config.get("serverIndex", "").trim() || DEFAULT_INDEX;
  output.appendLine(`No bundled server; resolving ${platform} from ${indexUrl}`);
  const index = JSON.parse((await fetch(indexUrl)).toString("utf8"));
  if (index.schema !== 1 || typeof index.version !== "string") throw new Error("Unsupported server index");
  if (!compatible(index.version)) throw new Error(`Server ${index.version} is incompatible; this extension requires ${SERVER_RANGE}`);
  const artifact = index.targets?.[platform];
  if (!artifact) throw new Error(`No treesitter-lsp server is published for ${platform}. Set treesitterLsp.path to a compatible server.`);
  const url = downloadUrl(artifact.url, indexUrl);
  const runtimeLibraries = libraries(artifact);
  const directory = path.join(context.globalStorageUri.fsPath, "server", index.version, platform);
  const destination = path.join(directory, executable(platform));
  await fs.promises.mkdir(directory, { recursive: true });
  if (fs.existsSync(destination)) {
    try {
      verify(await fs.promises.readFile(destination), artifact, `Cached treesitter-lsp ${platform}`);
      for (const library of runtimeLibraries) {
        verify(await fs.promises.readFile(path.join(directory, library.name)), library, `Cached ${library.name}`);
      }
      return destination;
    } catch (error) {
      output.appendLine(`Replacing invalid cached server: ${error.message}`);
    }
  }
  const data = await fetch(url);
  verify(data, artifact, `treesitter-lsp ${platform}`);
  await writeAtomic(destination, data);
  for (const library of runtimeLibraries) {
    const contents = await fetch(downloadUrl(library.url, indexUrl));
    verify(contents, library, library.name);
    await writeAtomic(path.join(directory, library.name), contents);
  }
  output.appendLine(`Installed treesitter-lsp ${index.version} at ${destination}`);
  return destination;
}

module.exports = { DEFAULT_INDEX, SERVER_RANGE, target, executable, compatible, fetch, verify, resolveServer };
