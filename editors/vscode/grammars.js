// editors/vscode/grammars.js
const { spawn } = require("child_process");

function run(server, args, output, token) {
  return new Promise((resolve, reject) => {
    const child = spawn(server, args, { stdio: ["ignore", "pipe", "pipe"] });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (data) => { stdout += data; });
    child.stderr.on("data", (data) => { stderr += data; output.append(data.toString()); });
    const cancel = token?.onCancellationRequested(() => child.kill());
    child.on("error", reject);
    child.on("close", (code) => {
      cancel?.dispose();
      if (code === 0) resolve(stdout);
      else reject(new Error(`treesitter-lsp grammar ${args[0]} exited with ${code}: ${stderr.trim()}`));
    });
  });
}

async function list(server, output, available = true) {
  const args = ["grammar", "list", "--json"];
  if (available) args.push("--available");
  return JSON.parse(await run(server, args, output));
}

async function select(server, output, available = true) {
  const statuses = await list(server, output, available);
  const choices = statuses.filter((status) => available || status.status !== "unmanaged").map((status) => ({
    label: status.name,
    description: status.status,
    detail: status.dependencies?.length ? `Also installs: ${status.dependencies.join(", ")}` : undefined,
    picked: false,
  }));
  return require("vscode").window.showQuickPick(choices, {
    canPickMany: true,
    placeHolder: available ? "Select Tree-sitter grammars to install" : "Select installed grammars to update",
  });
}

async function change(vscode, context, server, output, names, action, restart) {
  if (!names.length) return false;
  await vscode.window.withProgress({
    location: vscode.ProgressLocation.Notification,
    title: `Tree-sitter LSP: ${action === "install" ? "Installing" : "Updating"} ${names.join(", ")}`,
    cancellable: true,
  }, async (_progress, token) => {
    await run(server, ["grammar", action, ...names], output, token);
  });
  output.appendLine(`Grammar ${action} complete: ${names.join(", ")}`);
  await restart();
  return true;
}

async function install(vscode, context, server, output, restart, preselected) {
  const selected = preselected?.length
    ? preselected.map((name) => ({ label: name }))
    : await select(server, output, true);
  if (!selected) return false;
  return change(vscode, context, server, output, selected.map((item) => item.label), "install", restart);
}

async function update(vscode, context, server, output, restart) {
  const selected = await select(server, output, false);
  if (!selected) return false;
  const names = selected.map((item) => item.label);
  return names.length ? change(vscode, context, server, output, names, "update", restart) : false;
}

module.exports = { run, list, select, install, update };
