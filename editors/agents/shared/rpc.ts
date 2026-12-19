// editors/agents/shared/rpc.ts: JSON-RPC framing and file URIs for both hosts, free of Node and of the mod
// engine: messages travel as text, and Content-Length counts the UTF-8 bytes of the body.

const HEADER_END = "\r\n\r\n";
const CONTENT_LENGTH = /Content-Length:\s*(\d+)/i;

// Returns the number of bytes *text* takes in UTF-8 (a lone surrogate counts as the 3 bytes of U+FFFD).
export function utf8Length(text: string): number {
  let bytes = 0;
  for (let index = 0; index < text.length; index++) {
    const code = text.charCodeAt(index);
    if (code < 0x80) bytes += 1;
    else if (code < 0x800) bytes += 2;
    else if (code >= 0xd800 && code < 0xdc00 && isLow(text.charCodeAt(index + 1))) {
      bytes += 4;
      index++;
    } else bytes += 3;
  }
  return bytes;
}

// Returns the index of *text* where *bytes* UTF-8 bytes from *start* end, or -1 when the text is shorter.
function utf8Index(text: string, start: number, bytes: number): number {
  let index = start;
  while (bytes > 0) {
    if (index >= text.length) return -1;
    const code = text.charCodeAt(index);
    if (code < 0x80) bytes -= 1;
    else if (code < 0x800) bytes -= 2;
    else if (code >= 0xd800 && code < 0xdc00 && isLow(text.charCodeAt(index + 1))) {
      bytes -= 4;
      index++;
    } else bytes -= 3;
    index++;
  }
  return index;
}

function isLow(code: number): boolean {
  return code >= 0xdc00 && code < 0xe000;
}

// Returns *message* as one framed JSON-RPC message.
export function frame(message: object): string {
  const body = JSON.stringify(message);
  return `Content-Length: ${utf8Length(body)}\r\n\r\n${body}`;
}

// Splits framed messages out of text read in pieces; a message may span pieces.
export class Reader {
  private buffer = "";

  // Adds *text* and returns the messages it completes.
  push(text: string): unknown[] {
    this.buffer += text;
    const messages: unknown[] = [];
    for (;;) {
      const end = this.buffer.indexOf(HEADER_END);
      if (end < 0) break;
      const length = Number(CONTENT_LENGTH.exec(this.buffer.slice(0, end))?.[1]);
      const start = end + HEADER_END.length;
      if (!Number.isFinite(length)) {
        this.buffer = this.buffer.slice(start);
        continue;
      }
      const stop = utf8Index(this.buffer, start, length);
      if (stop < 0) break;
      const body = this.buffer.slice(start, stop);
      this.buffer = this.buffer.slice(stop);
      try {
        messages.push(JSON.parse(body));
      } catch {
        // A malformed message is dropped; the next one starts after it.
      }
    }
    return messages;
  }

  clear(): void {
    this.buffer = "";
  }
}

const DRIVE = /^[A-Za-z]:/;

// Returns the file URI of absolute *path* (POSIX, or Windows with a drive letter).
export function fileUri(path: string): string {
  const slashed = path.replace(/\\/g, "/");
  const segments = slashed.split("/").map((segment, index) =>
    index === 0 && DRIVE.test(segment) ? segment : encodeURIComponent(segment));
  return `file://${DRIVE.test(slashed) ? "/" : ""}${segments.join("/")}`;
}

// Returns the path of file *uri*.
export function uriPath(uri: string): string {
  const path = decodeURIComponent(uri.replace(/^file:\/\//, ""));
  return /^\/[A-Za-z]:/.test(path) ? path.slice(1) : path;
}
