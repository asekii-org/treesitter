// editors/agents/shared/client.ts: a language client for treesitter-lsp, independent of the host: the pi extension
// runs the server with Node, the Claude Code mod with `$.process`.
import { Reader, fileUri, frame } from "./rpc.ts";

export interface Position {
  line: number;
  character: number;
}

export interface Range {
  start: Position;
  end: Position;
}

export interface Diagnostic {
  range: Range;
  message: string;
}

// A running server: its standard input, and a way to end it.
export interface Channel {
  write(text: string): void;
  kill(): void;
}

// What the client needs of its host.
export interface Host {
  // Starts *argv* in *cwd*, handing standard output to *receive* and its end to *exited*; rejects when it cannot
  // start.
  spawn(argv: string[], cwd: string, receive: (text: string) => void, exited: (reason: string) => void): Promise<Channel>;
  readFile(path: string): Promise<string>;
  sleep(ms: number): Promise<void>;
}

// The part of an `AbortSignal` the client uses.
export interface Signal {
  readonly aborted: boolean;
  readonly reason?: unknown;
  addEventListener(type: "abort", listener: () => void, options?: { once?: boolean }): void;
  removeEventListener(type: "abort", listener: () => void): void;
}

export interface Settings {
  command: string;
  queryDirectories: string[];
  // Severity of syntax errors (`initializationOptions.diagnostics`); empty for the server's default.
  diagnostics?: string;
}

interface Pending {
  resolve(value: unknown): void;
  reject(error: Error): void;
}

interface Waiter {
  version: number;
  resolve(diagnostics: Diagnostic[] | undefined): void;
}

interface Message {
  id?: number;
  method?: string;
  params?: { uri?: string; version?: unknown; diagnostics?: Diagnostic[] };
  result?: unknown;
  error?: { message: string };
}

const SHUTDOWN_TIMEOUT = 1000;

// Starts the server on first use with the given working directory as its workspace folder, keeps the files it is
// asked about open, and restarts the server on the next request after it exits.
export class Client {
  readonly settings: Settings;
  private readonly host: Host;
  private channel: Channel | undefined;
  private ready: Promise<void> | undefined;
  private generation = 0;
  private readonly reader = new Reader();
  private nextId = 1;
  private readonly pending = new Map<number, Pending>();
  private readonly documents = new Map<string, { version: number; text: string }>();
  private readonly published = new Map<string, { version: number; diagnostics: Diagnostic[] }>();
  private readonly waiters = new Map<string, Waiter[]>();

  constructor(host: Host, settings: Settings) {
    this.host = host;
    this.settings = settings;
  }

  // Sends request *method* after opening or updating *path* from disk; *params* receives the document's URI.
  async request(root: string, path: string, method: string, params: (uri: string) => object, signal?: Signal): Promise<unknown> {
    await this.start(root);
    return this.send(method, params(await this.open(path)), signal);
  }

  // Sends request *method* that names no document.
  async call(root: string, method: string, params: object, signal?: Signal): Promise<unknown> {
    await this.start(root);
    return this.send(method, params, signal);
  }

  // Returns the diagnostics of *path* as on disk, or undefined when the server does not answer within *timeout* ms.
  async diagnostics(root: string, path: string, timeout: number): Promise<Diagnostic[] | undefined> {
    await this.start(root);
    const uri = await this.open(path);
    const version = this.documents.get(uri)?.version ?? 0;
    const known = this.published.get(uri);
    if (known && known.version >= version) return known.diagnostics;
    return new Promise((resolve) => {
      const waiter: Waiter = { version, resolve };
      const list = this.waiters.get(uri) ?? [];
      list.push(waiter);
      this.waiters.set(uri, list);
      void this.host.sleep(timeout).then(() => {
        const current = this.waiters.get(uri);
        const index = current?.indexOf(waiter) ?? -1;
        if (index < 0) return;
        current!.splice(index, 1);
        resolve(undefined);
      });
    });
  }

  async stop(): Promise<void> {
    const channel = this.channel;
    if (!channel) return;
    try {
      await Promise.race([this.send("shutdown", null), this.host.sleep(SHUTDOWN_TIMEOUT)]);
      this.write({ jsonrpc: "2.0", method: "exit" });
    } catch {
      // the server is gone already
    }
    this.reset(this.generation, new Error("treesitter-lsp stopped"));
    channel.kill();
  }

  private start(root: string): Promise<void> {
    this.ready ??= this.launch(root);
    return this.ready;
  }

  private async launch(root: string): Promise<void> {
    const generation = ++this.generation;
    const argv = [this.settings.command, "--stdio"];
    try {
      this.channel = await this.host.spawn(argv, root,
        (text) => {
          if (generation === this.generation) for (const message of this.reader.push(text)) this.dispatch(message as Message);
        },
        (reason) => this.reset(generation, new Error(`${this.settings.command} ${reason}`)));
    } catch (error) {
      this.reset(generation, error instanceof Error ? error : new Error(String(error)));
      throw new Error(`cannot start ${this.settings.command}: ${error instanceof Error ? error.message : String(error)}`);
    }
    const uri = fileUri(root);
    const options: Record<string, unknown> = { queryDirectories: this.settings.queryDirectories };
    if (this.settings.diagnostics) options.diagnostics = this.settings.diagnostics;
    await this.send("initialize", {
      processId: null,
      rootUri: uri,
      workspaceFolders: [{ uri, name: root }],
      capabilities: {},
      initializationOptions: options,
    });
    this.write({ jsonrpc: "2.0", method: "initialized", params: {} });
  }

  // Opens *path* or sends its new text when it changed on disk; returns its URI. Closes it when it is unreadable.
  private async open(path: string): Promise<string> {
    const uri = fileUri(path);
    let text: string;
    try {
      text = await this.host.readFile(path);
    } catch (error) {
      if (this.documents.delete(uri)) {
        this.published.delete(uri);
        this.write({ jsonrpc: "2.0", method: "textDocument/didClose", params: { textDocument: { uri } } });
      }
      throw error;
    }
    const known = this.documents.get(uri);
    if (!known) {
      this.documents.set(uri, { version: 1, text });
      this.write({
        jsonrpc: "2.0",
        method: "textDocument/didOpen",
        params: { textDocument: { uri, languageId: "", version: 1, text } },
      });
    } else if (known.text !== text) {
      known.version += 1;
      known.text = text;
      this.write({
        jsonrpc: "2.0",
        method: "textDocument/didChange",
        params: { textDocument: { uri, version: known.version }, contentChanges: [{ text }] },
      });
    }
    return uri;
  }

  private send(method: string, params: unknown, signal?: Signal): Promise<unknown> {
    if (signal?.aborted) return Promise.reject(signal.reason instanceof Error ? signal.reason : new Error("aborted"));
    if (!this.channel) return Promise.reject(new Error(`${this.settings.command} is not running`));
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const abort = () => {
        this.pending.delete(id);
        reject(signal!.reason instanceof Error ? signal!.reason : new Error("aborted"));
      };
      signal?.addEventListener("abort", abort, { once: true });
      this.pending.set(id, {
        resolve: (value) => {
          signal?.removeEventListener("abort", abort);
          resolve(value);
        },
        reject: (error) => {
          signal?.removeEventListener("abort", abort);
          reject(error);
        },
      });
      this.write({ jsonrpc: "2.0", id, method, params });
    });
  }

  private write(message: object): void {
    this.channel?.write(frame(message));
  }

  private dispatch(message: Message): void {
    if (message.method === "textDocument/publishDiagnostics") {
      const { uri, version, diagnostics } = message.params ?? {};
      if (typeof uri !== "string" || typeof version !== "number" || !diagnostics) return;
      this.published.set(uri, { version, diagnostics });
      const list = this.waiters.get(uri);
      if (!list) return;
      const remaining = list.filter((waiter) => {
        if (version < waiter.version) return true;
        waiter.resolve(diagnostics);
        return false;
      });
      if (remaining.length) this.waiters.set(uri, remaining);
      else this.waiters.delete(uri);
      return;
    }
    if (message.method !== undefined || message.id === undefined) return;
    const pending = this.pending.get(message.id);
    if (!pending) return;
    this.pending.delete(message.id);
    if (message.error) pending.reject(new Error(message.error.message));
    else pending.resolve(message.result);
  }

  // Forgets the server of *generation* when it is the current one, rejecting its requests with *error*.
  private reset(generation: number, error: Error): void {
    if (generation !== this.generation || (!this.channel && !this.ready)) return;
    this.generation++;
    this.channel = undefined;
    this.ready = undefined;
    this.reader.clear();
    for (const pending of this.pending.values()) pending.reject(error);
    this.pending.clear();
    this.documents.clear();
    this.published.clear();
    for (const list of this.waiters.values()) for (const waiter of list) waiter.resolve(undefined);
    this.waiters.clear();
  }
}
