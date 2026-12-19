// Answers Claude Code's LSP tool for files without an extension (`Makefile`, `.bashrc`, scripts run by their shebang
// line): Claude Code picks a language server by extension alone, so these reach none. The mod runs its own
// treesitter-lsp, which detects the grammar from the file name and first line.

import type { EngineInterface } from 'claude-code'

import { Client, type Host, type Settings } from '../../shared/client.ts'
import { extensionOf } from '../../shared/grammars.ts'
import { type Answer, Navigation, resolvePath, truncate } from '../../shared/navigation.ts'

export type LspOperation =
  | 'goToDefinition'
  | 'findReferences'
  | 'hover'
  | 'documentSymbol'
  | 'workspaceSymbol'
  | 'goToImplementation'
  | 'prepareCallHierarchy'
  | 'incomingCalls'
  | 'outgoingCalls'

export type LspInput = { operation: LspOperation; filePath: string; line: number; character: number; query?: string }

export type LspOutput = {
  operation: LspOperation
  result: string
  filePath: string
  resultCount?: number
  fileCount?: number
}

const NONE: Record<LspOperation, string> = {
  goToDefinition: 'No definition found.',
  findReferences: 'No references found.',
  hover: 'No hover information available.',
  documentSymbol: 'No symbols found in the document.',
  workspaceSymbol: 'No symbols found.',
  goToImplementation: 'No implementation found.',
  prepareCallHierarchy: 'No call hierarchy item found at this position.',
  incomingCalls: 'No incoming calls found.',
  outgoingCalls: 'No outgoing calls found.',
}

// One server per load, started on first use; a reload ends it with the module.
let navigation: Navigation | undefined
let client: Client | undefined

// Whether the mod answers *input* itself: a file without an extension, for an operation on that file.
export function answersFor(input: LspInput): boolean {
  return input.operation !== 'workspaceSymbol' && extensionOf(input.filePath) === ''
}

export async function answer($: EngineInterface, input: LspInput, settings: Settings): Promise<LspOutput> {
  const root = await $.session.cwd()
  const path = resolvePath(root, input.filePath)
  const at = { line: input.line - 1, character: input.character - 1 }
  const nav = navigationOf($, settings)

  let found: Answer
  switch (input.operation) {
    case 'goToDefinition':
      found = await nav.definition(root, path, at)
      break
    case 'goToImplementation':
      found = await nav.implementation(root, path, at)
      break
    case 'findReferences':
      found = await nav.references(root, path, at)
      break
    case 'hover':
      found = await nav.hover(root, path, at)
      break
    case 'documentSymbol':
      found = await nav.outline(root, path)
      break
    case 'workspaceSymbol':
      found = await nav.symbols(root, input.query ?? '')
      break
    case 'prepareCallHierarchy':
      found = await nav.prepareCalls(root, path, at)
      break
    case 'incomingCalls':
      found = await nav.calls(root, path, at, 'incoming')
      break
    case 'outgoingCalls':
      found = await nav.calls(root, path, at, 'outgoing')
      break
  }

  return {
    operation: input.operation,
    result: truncate(found.text || NONE[input.operation]),
    filePath: input.filePath,
    resultCount: found.count,
    fileCount: found.files,
  }
}

function navigationOf($: EngineInterface, settings: Settings): Navigation {
  if (navigation === undefined) {
    const host = hostOf($)
    client = new Client(host, settings)
    navigation = new Navigation(client, host.readFile)
  }
  return navigation
}

// The server runs as a child held open on both pipes; its output is pulled by a loop that ends with it.
function hostOf($: EngineInterface): Host {
  return {
    async spawn(argv, cwd, receive, exited) {
      const { token } = await $.process.open({ argv, cwd })
      void (async () => {
        try {
          for (;;) {
            const piece = await $.process.read({ token })
            if ('exit' in piece) {
              exited(piece.exit.signal ? `stopped by ${piece.exit.signal}` : `exited with status ${piece.exit.code}`)
              return
            }
            if (piece.stream === 'stdout' && 'text' in piece) receive(piece.text)
          }
        } catch (error) {
          exited(`stopped: ${error instanceof Error ? error.message : String(error)}`)
        }
      })()
      return {
        write: text => void $.process.send({ token, text }).catch(() => undefined),
        kill: () => void $.process.close({ token }).catch(() => undefined),
      }
    },
    readFile: path => $.fs.read(path),
    sleep: ms =>
      new Promise<void>(resolve => {
        $.clock.after(ms, resolve)
      }),
  }
}
