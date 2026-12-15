// editors/vscode/extension.js
const vscode = require("vscode");
const { LanguageClient } = require("vscode-languageclient/node");
const { resolveServer } = require("./server");
const grammars = require("./grammars");

let client;
let ready;
let serverPath;
let restarting;
const missing = new Set();

async function stop() {
  const current = client;
  client = undefined;
  ready = undefined;
  if (current) await current.stop();
}

async function start(context, output) {
  const config = vscode.workspace.getConfiguration("treesitterLsp");
  serverPath = await resolveServer(context, output);
  const languages = config.get("languages", []);
  const documentSelector = languages.length
    ? languages.map((language) => ({ language }))
    : [{ scheme: "file" }, { scheme: "untitled" }];
  const current = new LanguageClient(
    "treesitterLsp",
    "Tree-sitter LSP",
    { command: serverPath, args: ["--stdio"] },
    {
      documentSelector,
      outputChannel: output,
      initializationOptions: {
        queryDirectories: config.get("queryDirectories", []),
        diagnostics: config.get("diagnostics", "error"),
      },
    },
  );
  client = current;
  current.onNotification("treesitter/grammarMissing", ({ language }) => {
    if (!language || missing.has(language)) return;
    missing.add(language);
    vscode.window.showInformationMessage(
      `Tree-sitter grammar '${language}' is not installed.`,
      `Install ${language}`, "Manage Grammars", "Show Log",
    ).then(async (action) => {
      if (action === `Install ${language}`) {
        await installGrammars(context, output, [language]);
      } else if (action === "Manage Grammars") {
        await installGrammars(context, output);
      } else if (action === "Show Log") output.show(true);
    });
  });
  ready = current.start();
  await ready;
  if (client === current) output.appendLine(`Started ${serverPath}`);
}

async function reportStartError(error, output) {
  output.appendLine(error.stack || error.message);
  const action = await vscode.window.showErrorMessage(
    `Tree-sitter LSP could not start: ${error.message}`,
    "Retry", "Open Settings", "Installation Guide",
  );
  if (action === "Retry") await vscode.commands.executeCommand("treesitterLsp.restart");
  if (action === "Open Settings") await vscode.commands.executeCommand("workbench.action.openSettings", "treesitterLsp.path");
  if (action === "Installation Guide") await vscode.env.openExternal(vscode.Uri.parse("https://github.com/asekii-org/treesitter/blob/main/guides/vscode.rst"));
}

async function restart(context, output) {
  const run = async () => {
    await stop();
    try {
      await start(context, output);
    } catch (error) {
      await stop();
      await reportStartError(error, output);
    }
  };
  const pending = restarting ? restarting.then(run, run) : run();
  restarting = pending;
  try { await pending; } finally { if (restarting === pending) restarting = undefined; }
}

async function installGrammars(context, output, preselected) {
  if (!serverPath) return;
  try {
    if (await grammars.install(vscode, context, serverPath, output, () => restart(context, output), preselected)) {
      if (preselected) preselected.forEach((name) => missing.delete(name));
      else missing.clear();
    }
  } catch (error) {
    output.appendLine(error.stack || error.message);
    output.show(true);
    vscode.window.showErrorMessage(`Grammar installation failed: ${error.message}`, "Show Log").then((action) => {
      if (action) output.show(true);
    });
  }
}

async function updateGrammars(context, output) {
  if (!serverPath) return;
  try {
    if (await grammars.update(vscode, context, serverPath, output, () => restart(context, output))) missing.clear();
  } catch (error) {
    output.appendLine(error.stack || error.message);
    vscode.window.showErrorMessage(`Grammar update failed: ${error.message}`, "Show Log").then((action) => {
      if (action) output.show(true);
    });
  }
}

// Returns the server's semantic tokens of *document* as absolute
// `[line, column, length, type, modifiers]` entries, or `undefined` when unavailable.
async function semanticTokens(document) {
  const current = client;
  if (!current) return undefined;
  await ready;
  if (current !== client || !vscode.languages.match(current.clientOptions.documentSelector, document)) return undefined;
  const legend = current.initializeResult?.capabilities.semanticTokensProvider?.legend;
  if (!legend) return undefined;
  const result = await current.sendRequest("textDocument/semanticTokens/full", {
    textDocument: { uri: current.code2ProtocolConverter.asUri(document.uri) },
  });
  if (!result) return undefined;
  const tokens = [];
  const data = result.data;
  let line = 0;
  let column = 0;
  for (let index = 0; index + 4 < data.length; index += 5) {
    if (data[index] > 0) column = 0;
    line += data[index];
    column += data[index + 1];
    const modifiers = legend.tokenModifiers.filter((_, bit) => data[index + 4] & (1 << bit));
    tokens.push([line, column, data[index + 2], legend.tokenTypes[data[index + 3]], modifiers]);
  }
  return tokens;
}

exports.activate = async (context) => {
  const output = vscode.window.createOutputChannel("Tree-sitter LSP", { log: true });
  context.subscriptions.push(
    output,
    vscode.commands.registerCommand("treesitterLsp.restart", () => restart(context, output)),
    vscode.commands.registerCommand("treesitterLsp.installGrammar", () => installGrammars(context, output)),
    vscode.commands.registerCommand("treesitterLsp.updateGrammars", () => updateGrammars(context, output)),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (event.affectsConfiguration("treesitterLsp")) return restart(context, output);
    }),
  );
  await restart(context, output);
  return { semanticTokens };
};

exports.deactivate = stop;
