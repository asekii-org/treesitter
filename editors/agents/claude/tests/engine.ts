// Answers the engine beneath the mod in tests: files, the session, `treesitter-lsp` runs and a fake language server
// held open on `$.process.open`.

import type { On } from 'claude-code'

import { Reader, frame } from '../../shared/rpc.ts'

export const LSP_JSON = JSON.stringify({ treesitter: { extensionToLanguage: { '.py': 'python', '.rb': 'ruby' } } })

export type Fake = {
  // Argument vectors of every `$.process.run`.
  ran: string[][]
  // Texts of every toast.
  toasts: string[]
  // Methods the fake server received, in order.
  received: string[]
  // Argument vectors of every `$.process.open`.
  opened: string[][]
  // Ids of every pane opened and every row placed.
  panes: string[]
  placed: string[]
}

export type Options = {
  // `grammar list --json` output; undefined fails the run.
  grammars?: unknown[]
  // Whether `treesitter-lsp` starts at all.
  missing?: boolean
  // Files by path.
  files?: Record<string, string>
  // Results of the fake server by method.
  answers?: Record<string, unknown>
  // Whether panes and placed rows show; false stands for a surface without them.
  ui?: boolean
  // Holds every install and update until it settles.
  hold?: Promise<void>
}

export const typed = (command: string, args = '') =>
  ({ command, args, origin: { kind: 'composer' }, presentation: { isFullscreen: false, columns: 80 } }) as const

export function engine(on: On, options: Options = {}): Fake {
  const fake: Fake = { ran: [], toasts: [], received: [], opened: [], panes: [], placed: [] }
  const shown = options.ui ?? true
  const files: Record<string, string> = { '/plugin/.lsp.json': LSP_JSON, ...options.files }
  const reader = new Reader()
  const queue: string[] = []
  let wake: (() => void) | undefined

  on('fs.read', (_, e) => {
    const text = files[String(e.path)] ?? files[`/plugin/${String(e.path).split('/').pop()}`]
    if (text === undefined) return { deny: `ENOENT: ${String(e.path)}` }
    return { value: text }
  })
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.cwd', () => ({ value: '/work' }))
  on('ui.open', (_, e) => {
    if (shown) fake.panes.push(e.id)
    return { value: shown ? { isPlaced: true } : { isPlaced: false, reason: 'unsupported' } }
  })
  on('ui.close', () => ({ value: undefined }))
  on('ui.place', (_, e) => {
    if (shown) fake.placed.push(e.id)
    return { value: shown ? { isPlaced: true, requestId: e.id } : { isPlaced: false, reason: 'unsupported' } }
  })
  on('ui.invalidate', () => ({ value: undefined }))
  on('ui.toast', (_, e) => {
    fake.toasts.push(String(e.text))
    return { value: undefined }
  })
  on('clock.now', () => ({ value: 1_700_000_000_000 }))
  on('process.run', async (_, e) => {
    fake.ran.push([...e.argv])
    if (options.missing) return { deny: 'spawn treesitter-lsp ENOENT' }
    const list = e.argv[1] === 'grammar' && e.argv[2] === 'list'
    if (e.argv[1] === 'grammar' && !list) await options.hold
    const failed = list && options.grammars === undefined
    const stdout = list ? JSON.stringify(options.grammars ?? []) : `${e.argv.slice(1).join(' ')} done\n`
    return {
      value: { exitCode: failed ? 1 : 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
    }
  })
  on('process.open', (_, e) => {
    fake.opened.push([...e.argv])
    return { value: { pid: 1 } }
  })
  on('process.send', (_, e) => {
    for (const message of reader.push(String((e as { text?: unknown }).text ?? '')) as {
      id?: number
      method: string
    }[]) {
      fake.received.push(message.method)
      if (message.id === undefined) continue
      const result = message.method === 'initialize' ? { capabilities: {} } : (options.answers?.[message.method] ?? null)
      queue.push(frame({ jsonrpc: '2.0', id: message.id, result }))
      wake?.()
    }
    return { value: undefined }
  })
  on('process.read', async () => {
    while (queue.length === 0) await new Promise<void>(resolve => (wake = resolve))
    return { value: { stream: 'stdout', text: queue.shift()! } }
  })
  on('process.close', () => ({ value: undefined }))
  on('tool.call', () => ({ result: { operation: 'hover', result: 'from Claude Code', filePath: 'x' } }))
  on('command.run', () => ({ text: 'markdown command' }))
  return fake
}

// Resolves after the hooks an earlier call started without awaiting them have run.
export async function settle(): Promise<void> {
  for (let turn = 0; turn < 100; turn++) await Promise.resolve()
}
