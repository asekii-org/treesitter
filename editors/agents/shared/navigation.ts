// editors/agents/shared/navigation.ts: code navigation over a `Client`, answered as plain text for an agent: the pi
// tools and the Claude Code mod's answers to the LSP tool both use it.
import type { Client, Position, Range, Signal } from "./client.ts";
import { uriPath, utf8Length } from "./rpc.ts";

export interface Location {
  uri: string;
  range: Range;
}

interface DocumentSymbol {
  name: string;
  kind: number;
  range: Range;
  children?: DocumentSymbol[];
}

interface SymbolInformation {
  name: string;
  kind: number;
  location: Location;
}

export interface CallItem {
  name: string;
  kind: number;
  uri: string;
  selectionRange: Range;
}

interface Call {
  from?: CallItem;
  to?: CallItem;
  fromRanges: Range[];
}

// A navigation result: its text (empty when nothing was found), the number of results and of files holding them.
export interface Answer {
  text: string;
  count: number;
  files: number;
}

export type Direction = "incoming" | "outgoing";

const MAX_LINES = 2000;
const MAX_BYTES = 50 * 1024;

const SYMBOL_KINDS = [
  "", "file", "module", "namespace", "package", "class", "method", "property", "field", "constructor", "enum",
  "interface", "function", "variable", "constant", "string", "number", "boolean", "array", "object", "key", "null",
  "enum member", "struct", "event", "operator", "type parameter",
];

const IDENTIFIER = /[\p{L}\p{N}_$]/u;
const NEWLINE = /\r\n|\r|\n/;

const NONE: Answer = { text: "", count: 0, files: 0 };

// Answers navigation requests for the files below a workspace root; *read* returns a file's text.
export class Navigation {
  private readonly client: Client;
  private readonly read: (path: string) => Promise<string>;

  constructor(client: Client, read: (path: string) => Promise<string>) {
    this.client = client;
    this.read = read;
  }

  // Lists the definitions of *path*, nested by scope.
  async outline(root: string, path: string, signal?: Signal): Promise<Answer> {
    const symbols = (await this.client.request(root, path, "textDocument/documentSymbol",
      (uri) => ({ textDocument: { uri } }), signal)) as DocumentSymbol[] | null;
    const lines: string[] = [];
    const walk = (list: DocumentSymbol[], depth: number) => {
      for (const symbol of list) {
        lines.push(`${"  ".repeat(depth)}${symbol.range.start.line + 1}: ${kind(symbol.kind)} ${symbol.name}`);
        walk(symbol.children ?? [], depth + 1);
      }
    };
    walk(symbols ?? [], 0);
    return lines.length ? { text: lines.join("\n"), count: lines.length, files: 1 } : NONE;
  }

  // Finds definitions whose names hold *query* as a case-insensitive subsequence.
  async symbols(root: string, query: string, signal?: Signal): Promise<Answer> {
    const symbols = ((await this.client.call(root, "workspace/symbol", { query }, signal)) ?? []) as SymbolInformation[];
    const lines = symbols.map((symbol) => `${locate(root, symbol.location)} ${kind(symbol.kind)} ${symbol.name}`);
    return lines.length ? { text: lines.join("\n"), count: lines.length, files: fileCount(symbols.map((s) => s.location)) } : NONE;
  }

  definition(root: string, path: string, at: Position, signal?: Signal): Promise<Answer> {
    return this.locations(root, path, at, "textDocument/definition", signal);
  }

  implementation(root: string, path: string, at: Position, signal?: Signal): Promise<Answer> {
    return this.locations(root, path, at, "textDocument/implementation", signal);
  }

  // Finds the references to the symbol at *at*, its definitions included.
  references(root: string, path: string, at: Position, signal?: Signal): Promise<Answer> {
    return this.locations(root, path, at, "textDocument/references", signal, { context: { includeDeclaration: true } });
  }

  // Shows the first line of each definition of the symbol at *at*, with its documentation.
  async hover(root: string, path: string, at: Position, signal?: Signal): Promise<Answer> {
    const hover = (await this.position(root, path, at, "textDocument/hover", signal)) as
      { contents?: { value?: string } | string } | null;
    const contents = hover?.contents;
    const text = (typeof contents === "string" ? contents : contents?.value) ?? "";
    return text ? { text, count: 1, files: 1 } : NONE;
  }

  // Lists the functions the symbol at *at* is (prepared as a call hierarchy item).
  async prepareCalls(root: string, path: string, at: Position, signal?: Signal): Promise<Answer> {
    const items = await this.items(root, path, at, signal);
    const lines = items.map((item) => `${kind(item.kind)} ${item.name} (${locate(root, { uri: item.uri, range: item.selectionRange })})`);
    return lines.length ? { text: lines.join("\n"), count: lines.length, files: fileCount(items.map((item) => ({ uri: item.uri, range: item.selectionRange }))) } : NONE;
  }

  // Lists the callers (*direction* incoming) or the callees (outgoing) of the function at *at*, with the lines of
  // the calls.
  async calls(root: string, path: string, at: Position, direction: Direction, signal?: Signal): Promise<Answer> {
    const sections: string[] = [];
    const sites: Location[] = [];
    for (const item of await this.items(root, path, at, signal)) {
      const calls = ((await this.client.call(root, `callHierarchy/${direction}Calls`, { item }, signal)) ?? []) as Call[];
      for (const call of calls) {
        const other = direction === "incoming" ? call.from : call.to;
        if (!other) continue;
        const file = direction === "incoming" ? other.uri : item.uri;
        const header = `${kind(other.kind)} ${other.name} (${locate(root, { uri: other.uri, range: other.selectionRange })})`;
        const locations = call.fromRanges.map((range) => ({ uri: file, range }));
        sites.push({ uri: other.uri, range: other.selectionRange });
        sections.push(`${header}\n${indent(await this.quote(root, locations))}`);
      }
    }
    return sections.length ? { text: sections.join("\n"), count: sections.length, files: fileCount(sites) } : NONE;
  }

  private async items(root: string, path: string, at: Position, signal?: Signal): Promise<CallItem[]> {
    return ((await this.position(root, path, at, "textDocument/prepareCallHierarchy", signal)) ?? []) as CallItem[];
  }

  private async locations(root: string, path: string, at: Position, method: string, signal?: Signal,
    extra: object = {}): Promise<Answer> {
    const found = (await this.position(root, path, at, method, signal, extra)) as Location | Location[] | null;
    const locations = found === null ? [] : Array.isArray(found) ? found : [found];
    return locations.length
      ? { text: await this.quote(root, locations), count: locations.length, files: fileCount(locations) }
      : NONE;
  }

  private position(root: string, path: string, at: Position, method: string, signal?: Signal,
    extra: object = {}): Promise<unknown> {
    return this.client.request(root, path, method, (uri) => ({ textDocument: { uri }, position: at, ...extra }), signal);
  }

  // Formats *locations* one per line, each followed by the text of its line.
  private async quote(root: string, locations: Location[]): Promise<string> {
    const files = new Map<string, Promise<string[]>>();
    const lines = await Promise.all(locations.map(async (location) => {
      const path = uriPath(location.uri);
      let text = files.get(path);
      if (!text) {
        text = this.read(path).then((content) => content.split(NEWLINE), () => []);
        files.set(path, text);
      }
      const line = (await text)[location.range.start.line]?.trim();
      return line ? `${locate(root, location)}: ${line}` : locate(root, location);
    }));
    return lines.join("\n");
  }
}

// Resolves *path* (a leading "@" is dropped) against the absolute directory *root*.
export function resolvePath(root: string, path: string): string {
  const name = path.startsWith("@") ? path.slice(1) : path;
  if (isAbsolute(name)) return name;
  const parts: string[] = [];
  for (const part of `${root}/${name}`.split(/[\\/]+/)) {
    if (part === "..") parts.pop();
    else if (part !== "." && part !== "") parts.push(part);
  }
  const drive = /^[A-Za-z]:$/.test(parts[0] ?? "");
  return drive ? parts.join("/") : `/${parts.join("/")}`;
}

export function isAbsolute(path: string): boolean {
  return path.startsWith("/") || /^[A-Za-z]:[\\/]/.test(path);
}

// Returns the position of the first whole-word occurrence of *symbol* on 1-based *line* of *text*, else of its first
// occurrence; throws when the line does not hold it.
export function find(text: string, line: number, symbol: string, path: string): Position {
  const lines = text.split(NEWLINE);
  const content = lines[line - 1];
  if (content === undefined) throw new Error(`${path} has ${lines.length} lines, not ${line}`);
  let first = -1;
  for (let index = content.indexOf(symbol); index >= 0; index = content.indexOf(symbol, index + 1)) {
    if (first < 0) first = index;
    const before = content[index - 1];
    const after = content[index + symbol.length];
    if (!(before && IDENTIFIER.test(before)) && !(after && IDENTIFIER.test(after))) return { line: line - 1, character: index };
  }
  if (first < 0) throw new Error(`${symbol} is not on line ${line} of ${path}: ${content.trim()}`);
  return { line: line - 1, character: first };
}

// Returns *text* cut to MAX_LINES lines and MAX_BYTES bytes, with a note of what was left out.
export function truncate(text: string): string {
  const lines = text.split("\n");
  const kept: string[] = [];
  let bytes = 0;
  for (const line of lines) {
    bytes += utf8Length(line) + 1;
    if (kept.length >= MAX_LINES || bytes > MAX_BYTES) break;
    kept.push(line);
  }
  const cut = kept.length < lines.length ? `\n[${lines.length - kept.length} more lines not shown]` : "";
  return kept.join("\n") + cut;
}

export function count(n: number, noun: string): string {
  return `${n} ${noun}${n === 1 ? "" : "s"}`;
}

// Formats *path* and *at* as `path:line:column`, 1-based, the path relative to *root* when below it.
export function place(root: string, path: string, at: Position): string {
  const prefix = root.endsWith("/") ? root : `${root}/`;
  const shown = path.startsWith(prefix) ? path.slice(prefix.length) : path;
  return `${shown}:${at.line + 1}:${at.character + 1}`;
}

function locate(root: string, location: Location): string {
  return place(root, uriPath(location.uri), location.range.start);
}

function kind(value: number): string {
  return SYMBOL_KINDS[value] || "symbol";
}

function indent(text: string): string {
  return text.replace(/^/gm, "  ");
}

function fileCount(locations: Location[]): number {
  return new Set(locations.map((location) => location.uri)).size;
}
