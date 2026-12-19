// editors/agents/pi/extensions/index.ts: the pi extension; code-navigation tools, diagnostics after edits, grammar
// commands and notices from treesitter-lsp.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { execFile, spawn } from "node:child_process";
import { readFile } from "node:fs/promises";
import { delimiter } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { Client, type Diagnostic, type Host } from "../../shared/client.ts";
import { type GrammarStatus, grammarFor, grammarReport, parseGrammars, usable } from "../../shared/grammars.ts";
import {
  type Answer, type Direction, Navigation, count, find, place, resolvePath, truncate,
} from "../../shared/navigation.ts";

interface Target {
  path: string;
  line: number;
  symbol: string;
}

interface Context {
  cwd: string;
  hasUI?: boolean;
  ui: { notify(message: string, type?: "info" | "warning" | "error"): void };
}

const DIAGNOSTICS_TIMEOUT = 2000;
const COMMAND_TIMEOUT = 600_000;

const TARGET = {
  path: { type: "string", description: "File path, relative to the working directory or absolute" },
  line: { type: "integer", minimum: 1, description: "1-based line holding the symbol" },
  symbol: { type: "string", minLength: 1, description: "The symbol's name as written on that line (first occurrence)" },
};

const LSP_JSON = fileURLToPath(new URL("../../.lsp.json", import.meta.url));

const host: Host = {
  async spawn(argv, cwd, receive, exited) {
    const child = spawn(argv[0]!, argv.slice(1), { cwd, stdio: ["pipe", "pipe", "ignore"] });
    await new Promise<void>((resolve, reject) => {
      child.once("spawn", resolve);
      child.once("error", reject);
    });
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", receive);
    child.stdin.on("error", () => {});
    child.on("exit", (code, signal) => exited(signal ? `stopped by ${signal}` : `exited with status ${code}`));
    return {
      write: (text) => void child.stdin.write(text),
      kill: () => void child.kill(),
    };
  },
  readFile: (path) => readFile(path, "utf8"),
  sleep: (ms) => sleep(ms),
};

export default function (pi: ExtensionAPI): void {
  const command = process.env.TREESITTER_LSP || "treesitter-lsp";
  const queries = (process.env.TREESITTER_LSP_QUERIES ?? "").split(delimiter).filter((directory) => directory !== "");
  const client = new Client(host, { command, queryDirectories: queries });
  const navigation = new Navigation(client, host.readFile);
  const languages = readFile(LSP_JSON, "utf8")
    .then((text) => (JSON.parse(text) as { treesitter: { extensionToLanguage: Record<string, string> } })
      .treesitter.extensionToLanguage)
    .catch(() => ({}) as Record<string, string>);
  let grammars: Promise<GrammarStatus[] | undefined> | undefined;
  const warned = new Set<string>();

  // Runs the server's command line with *args*; rejects when it cannot start.
  function run(args: string[], timeout = 30_000): Promise<{ code: number; output: string }> {
    return new Promise((resolve, reject) => {
      execFile(command, args, { timeout, maxBuffer: 16 * 1024 * 1024 }, (error, stdout, stderr) => {
        if (error && typeof error.code !== "number") return reject(error);
        const output = [stdout.trimEnd(), stderr.trimEnd()].filter((part) => part !== "").join("\n");
        resolve({ code: typeof error?.code === "number" ? error.code : 0, output });
      });
    });
  }

  function installed(): Promise<GrammarStatus[] | undefined> {
    grammars ??= run(["grammar", "list", "--json"])
      .then(({ code, output }) => (code === 0 ? parseGrammars(output) : undefined))
      .catch(() => undefined);
    return grammars;
  }

  // Warns once per grammar when *path*'s grammar is known but not installed.
  async function checkGrammar(path: string, ctx: Context): Promise<void> {
    const grammar = grammarFor(await languages, path);
    const list = await installed();
    if (!grammar || !list || warned.has(grammar)) return;
    if (list.some((status) => status.name === grammar && usable(status))) return;
    warned.add(grammar);
    if (ctx.hasUI !== false) {
      ctx.ui.notify(`treesitter-lsp: no ${grammar} grammar installed; run /treesitter-install ${grammar}`, "warning");
    }
  }

  pi.on("session_start", async (_event, ctx) => {
    try {
      await run(["--version"]);
    } catch {
      ctx.ui.notify(`treesitter-lsp: ${command} not found; code navigation and diagnostics are off`, "warning");
    }
  });

  pi.on("session_shutdown", async () => {
    await client.stop();
  });

  pi.on("tool_result", async (event, ctx) => {
    if ((event.toolName !== "edit" && event.toolName !== "write") || event.isError) return;
    const input = event.input.path;
    if (typeof input !== "string") return;
    const path = resolvePath(ctx.cwd, input);
    void checkGrammar(path, ctx);
    let diagnostics: Diagnostic[] | undefined;
    try {
      diagnostics = await client.diagnostics(ctx.cwd, path, DIAGNOSTICS_TIMEOUT);
    } catch {
      return;
    }
    if (!diagnostics?.length) return;
    const lines = diagnostics.map((diagnostic) => `${place(ctx.cwd, path, diagnostic.range.start)} ${diagnostic.message}`);
    const text = `treesitter-lsp: ${count(diagnostics.length, "problem")} after the change:\n${lines.join("\n")}`;
    return { content: [...event.content, { type: "text", text }] };
  });

  pi.registerCommand("treesitter-grammars", {
    description: "List the Tree-sitter grammars (--available adds the installable ones)",
    handler: async (args: string, ctx: Context) => {
      const available = args.split(/\s+/).includes("--available");
      await report(ctx, ["grammar", "list", "--json", ...(available ? ["--available"] : [])], (output) =>
        grammarReport(parseGrammars(output) ?? []));
    },
  });

  pi.registerCommand("treesitter-install", {
    description: "Install Tree-sitter grammars: NAME... or --all",
    handler: async (args: string, ctx: Context) => {
      const names = args.split(/\s+/).filter((name) => name !== "");
      if (!names.length) return ctx.ui.notify("usage: /treesitter-install NAME... | --all", "warning");
      await report(ctx, ["grammar", "install", ...names]);
    },
  });

  pi.registerCommand("treesitter-update", {
    description: "Update installed Tree-sitter grammars (all, or NAME...)",
    handler: async (args: string, ctx: Context) => {
      await report(ctx, ["grammar", "update", ...args.split(/\s+/).filter((name) => name !== "")]);
    },
  });

  // Runs a grammar command and shows its output; *format* rewrites the output of a successful run.
  async function report(ctx: Context, args: string[], format?: (output: string) => string): Promise<void> {
    let text: string;
    let failed = false;
    try {
      const { code, output } = await run(args, COMMAND_TIMEOUT);
      failed = code !== 0;
      text = !failed && format ? format(output) : output || "(no output)";
    } catch (error) {
      failed = true;
      text = `cannot run ${command}: ${error instanceof Error ? error.message : String(error)}`;
    }
    if (args[1] !== "list") grammars = undefined;
    pi.sendMessage({ customType: "treesitter-lsp", content: text, display: true }, { triggerTurn: false });
    if (failed) ctx.ui.notify(`treesitter-lsp: ${args.slice(0, 2).join(" ")} failed`, "warning");
  }

  pi.registerTool({
    name: "ts_outline",
    label: "Outline",
    description: "List the definitions of a file (classes, functions, methods, …) with their lines, nested by scope.",
    promptSnippet: "List a file's definitions with their lines",
    parameters: {
      type: "object",
      properties: { path: TARGET.path },
      required: ["path"],
      additionalProperties: false,
    },
    async execute(_id: string, params: { path: string }, signal: AbortSignal | undefined, _update: unknown, ctx: { cwd: string }) {
      const answer = await navigation.outline(ctx.cwd, resolvePath(ctx.cwd, params.path), signal);
      return result(answer, `No definitions found in ${params.path}.`);
    },
  });

  pi.registerTool({
    name: "ts_symbols",
    label: "Workspace symbols",
    description:
      "Find definitions by name in the files below the working directory. The query matches names by " +
      "case-insensitive subsequence; at most 500 symbols are returned.",
    promptSnippet: "Find definitions by name across the workspace",
    parameters: {
      type: "object",
      properties: { query: { type: "string", minLength: 1, description: "Name or part of a name" } },
      required: ["query"],
      additionalProperties: false,
    },
    async execute(_id: string, params: { query: string }, signal: AbortSignal | undefined, _update: unknown, ctx: { cwd: string }) {
      const answer = await navigation.symbols(ctx.cwd, params.query, signal);
      return result(answer, `No definitions match ${JSON.stringify(params.query)}.`);
    },
  });

  pi.registerTool({
    name: "ts_definition",
    label: "Definition",
    description: "Find where the symbol named on a line is defined, in the same file or across the workspace.",
    promptSnippet: "Go to the definition of a symbol",
    promptGuidelines: [
      "ts_definition, ts_references, ts_hover and ts_calls take a file, a 1-based line and the symbol's name as written on that line.",
    ],
    parameters: { type: "object", properties: TARGET, required: ["path", "line", "symbol"], additionalProperties: false },
    async execute(_id: string, params: Target, signal: AbortSignal | undefined, _update: unknown, ctx: { cwd: string }) {
      const [path, at] = await target(ctx.cwd, params);
      return result(await navigation.definition(ctx.cwd, path, at, signal), `No definition found for ${params.symbol}.`);
    },
  });

  pi.registerTool({
    name: "ts_references",
    label: "References",
    description: "Find the references to the symbol named on a line, its definitions included, across the workspace.",
    promptSnippet: "Find the references to a symbol",
    parameters: { type: "object", properties: TARGET, required: ["path", "line", "symbol"], additionalProperties: false },
    async execute(_id: string, params: Target, signal: AbortSignal | undefined, _update: unknown, ctx: { cwd: string }) {
      const [path, at] = await target(ctx.cwd, params);
      return result(await navigation.references(ctx.cwd, path, at, signal), `No references found for ${params.symbol}.`);
    },
  });

  pi.registerTool({
    name: "ts_hover",
    label: "Hover",
    description:
      "Show the first line of each definition of the symbol named on a line (at most 5), with its documentation " +
      "when the grammar's tags query captures it.",
    promptSnippet: "Show the definition lines of a symbol",
    parameters: { type: "object", properties: TARGET, required: ["path", "line", "symbol"], additionalProperties: false },
    async execute(_id: string, params: Target, signal: AbortSignal | undefined, _update: unknown, ctx: { cwd: string }) {
      const [path, at] = await target(ctx.cwd, params);
      return result(await navigation.hover(ctx.cwd, path, at, signal), `No information found for ${params.symbol}.`);
    },
  });

  pi.registerTool({
    name: "ts_calls",
    label: "Calls",
    description:
      "List the callers of the function named on a line (incoming) or the functions it calls (outgoing), " +
      "with the lines of the calls.",
    promptSnippet: "List the callers or callees of a function",
    parameters: {
      type: "object",
      properties: {
        ...TARGET,
        direction: { type: "string", enum: ["incoming", "outgoing"] as const, description: "incoming: callers; outgoing: callees" },
      },
      required: ["path", "line", "symbol", "direction"],
      additionalProperties: false,
    },
    async execute(_id: string, params: Target & { direction: Direction }, signal: AbortSignal | undefined,
      _update: unknown, ctx: { cwd: string }) {
      const [path, at] = await target(ctx.cwd, params);
      const none = params.direction === "incoming" ? "No callers found" : "No calls found";
      return result(await navigation.calls(ctx.cwd, path, at, params.direction, signal), `${none} for ${params.symbol}.`);
    },
  });
}

// Resolves *target* to an absolute path and the position of its symbol.
async function target(root: string, target: Target) {
  const path = resolvePath(root, target.path);
  return [path, find(await host.readFile(path), target.line, target.symbol, path)] as const;
}

// Returns a tool result holding *answer*'s text, or *none* when it found nothing.
function result(answer: Answer, none: string) {
  return { content: [{ type: "text" as const, text: truncate(answer.text || none) }], details: {} };
}
