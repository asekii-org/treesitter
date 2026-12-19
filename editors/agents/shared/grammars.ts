// editors/agents/shared/grammars.ts: the grammars `treesitter-lsp grammar list --json` reports, and the grammar a
// file needs.

export interface GrammarStatus {
  name: string;
  status: string;
  installed?: string | null;
  platform?: string | null;
  dependencies?: string[];
}

// States in which a grammar parses files.
const USABLE = new Set(["installed", "unmanaged", "current", "update"]);

// Returns the grammars in *json*, or undefined when it is no list of grammars.
export function parseGrammars(json: string): GrammarStatus[] | undefined {
  let value: unknown;
  try {
    value = JSON.parse(json);
  } catch {
    return undefined;
  }
  if (!Array.isArray(value)) return undefined;
  return value.filter((item): item is GrammarStatus =>
    typeof item === "object" && item !== null && typeof item.name === "string" && typeof item.status === "string");
}

export function usable(status: GrammarStatus): boolean {
  return USABLE.has(status.status);
}

// Returns the grammar for a file at *path* by the plugin's extension table *languages*, or undefined when the table
// has none for its extension.
export function grammarFor(languages: Record<string, string>, path: string): string | undefined {
  const extension = extensionOf(path);
  if (extension === "") return undefined;
  return languages[extension] ?? languages[extension.toLowerCase()];
}

// Returns the extension of the file at *path* with its dot (".py"), or "" for none (`Makefile`, `.bashrc`).
export function extensionOf(path: string): string {
  const name = path.slice(Math.max(path.lastIndexOf("/"), path.lastIndexOf("\\")) + 1);
  const dot = name.lastIndexOf(".");
  return dot <= 0 ? "" : name.slice(dot);
}

// Formats *grammars* as a table: name, state, installed revision.
export function grammarReport(grammars: GrammarStatus[]): string {
  if (!grammars.length) return "No grammars installed. List the installable ones with --available.";
  const width = Math.max(...grammars.map((grammar) => grammar.name.length));
  const lines = grammars.map((grammar) => {
    const revision = grammar.installed ? ` ${grammar.installed}` : "";
    return `${grammar.name.padEnd(width)}  ${grammar.status}${revision}`;
  });
  const missing = grammars.filter((grammar) => grammar.status === "broken").length;
  if (missing) lines.push("", `${missing} broken: reinstall with install NAME --force.`);
  return lines.join("\n");
}
