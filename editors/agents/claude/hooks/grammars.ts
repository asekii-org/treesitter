// The grammars treesitter-lsp has installed, the grammar a file needs, and the grammar commands.

import type { CommandRunResult, EngineInterface } from 'claude-code'

import { type GrammarStatus, grammarFor, grammarReport, parseGrammars, usable } from '../../shared/grammars.ts'

export const COMMAND = 'treesitter-lsp'

export type GrammarAction = 'list' | 'install' | 'update'

const LIST_TIMEOUT_MS = 30_000
// $.process.run's ceiling; installing every grammar downloads and verifies each archive.
export const INSTALL_TIMEOUT_MS = 600_000

// Read once per load; an install or update forgets the list.
let installed: Promise<GrammarStatus[] | undefined> | undefined
let languages: Promise<Record<string, string>> | undefined

export function run($: EngineInterface, args: readonly string[], timeoutMs = LIST_TIMEOUT_MS) {
  return $.process.run([COMMAND, ...args], { timeoutMs })
}

// Makes the next `installedGrammars` list them again, after an install or update.
export function forgetInstalled(): void {
  installed = undefined
}

// Never rejects: undefined when the server cannot list its grammars.
export function installedGrammars($: EngineInterface): Promise<GrammarStatus[] | undefined> {
  installed ??= run($, ['grammar', 'list', '--json']).then(
    ({ exitCode, stdout }) => (exitCode === 0 ? parseGrammars(stdout) : undefined),
    () => undefined,
  )
  return installed
}

// The extension table of .lsp.json, whose languages are grammar names.
function languagesOf($: EngineInterface): Promise<Record<string, string>> {
  languages ??= $.fs.read(`${$.plugin.root}/.lsp.json`).then(
    text => (JSON.parse(text) as { treesitter: { extensionToLanguage: Record<string, string> } }).treesitter.extensionToLanguage,
    () => ({}),
  )
  return languages
}

// The grammar *path* needs when it is known and not installed. Never rejects.
export async function missingGrammar($: EngineInterface, path: string): Promise<string | undefined> {
  const grammar = grammarFor(await languagesOf($), path)
  if (grammar === undefined) return undefined
  const list = await installedGrammars($)
  if (list === undefined || list.some(status => status.name === grammar && usable(status))) return undefined
  return grammar
}

// Runs `treesitter-lsp grammar <action>` with the words of *args* and answers the command with its output.
export async function grammarCommand($: EngineInterface, action: GrammarAction, args: string): Promise<CommandRunResult> {
  const words = args.split(/\s+/).filter(word => word !== '')
  if (action === 'install' && words.length === 0) {
    return { text: 'usage: /treesitter-lsp:install NAME... | --all [--force]', exitCode: 2, isTextDisplayOnly: true }
  }

  const argv =
    action === 'list'
      ? ['grammar', 'list', '--json', ...(words.includes('--available') ? ['--available'] : [])]
      : ['grammar', action, ...words]
  let ran: Awaited<ReturnType<typeof run>>
  try {
    ran = await run($, argv, action === 'list' ? LIST_TIMEOUT_MS : INSTALL_TIMEOUT_MS)
  } catch (error) {
    return { text: `cannot run ${COMMAND}: ${error instanceof Error ? error.message : String(error)}`, exitCode: 127 }
  }
  if (action !== 'list') forgetInstalled()

  if (action === 'list' && ran.exitCode === 0) {
    return { text: grammarReport(parseGrammars(ran.stdout) ?? []), exitCode: 0, isTextDisplayOnly: true }
  }
  const text = [ran.stdout.trimEnd(), ran.stderr.trimEnd()].filter(part => part !== '').join('\n')
  return { text: text || '(no output)', exitCode: ran.exitCode }
}
