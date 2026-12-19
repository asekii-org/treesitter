// Tells the person what Claude Code's LSP support keeps in its debug log: a server that does not start, and a
// grammar that is not installed, which leaves a file's LSP results empty.

import { atom, read, update } from 'claude-code'
import type { EngineInterface } from 'claude-code'

import type { WarnedGrammars } from '../types'
import { COMMAND, missingGrammar, run } from './grammars'

const WARNED = atom({ plugin: 'treesitter-lsp', key: 'warned' } as const, [] as WarnedGrammars)

const TOAST_MS = 10_000

// Whether the last check found the server missing; checked again at every session start and reload.
let serverMissing = false

export function isServerMissing(): boolean {
  return serverMissing
}

// Runs `treesitter-lsp --version`, and tells the person when it cannot start. Never rejects.
export async function checkServer($: EngineInterface): Promise<void> {
  const wasMissing = serverMissing
  try {
    const { exitCode } = await run($, ['--version'])
    serverMissing = exitCode !== 0
  } catch {
    serverMissing = true
  }
  // The band above the prompt follows the result.
  if (serverMissing !== wasMissing) $.ui.invalidate('ui.render')
  if (wasMissing && !serverMissing) {
    // Claude Code does not retry a language server that failed to start.
    $.ui.toast(`treesitter-lsp: ${COMMAND} starts now; run /reload-plugins or restart Claude Code to use it.`, {
      timeoutMs: TOAST_MS,
    })
  }
  if (serverMissing) {
    $.ui.toast(
      `treesitter-lsp: ${COMMAND} is not on PATH or does not start; Tree-sitter diagnostics and navigation are off. ` +
        'See guides/claude_code.rst to install it.',
      { timeoutMs: TOAST_MS },
    )
  }
}

// The note for the model when *path*'s grammar is not installed, after telling the person once per grammar.
// Never rejects.
export async function grammarNotice($: EngineInterface, path: string): Promise<string | undefined> {
  if (serverMissing) return undefined
  const grammar = await missingGrammar($, path)
  if (grammar === undefined) return undefined

  try {
    if (!(await read($, WARNED)).includes(grammar)) {
      await update($, WARNED, list => [...list, grammar])
      $.ui.toast(`treesitter-lsp: no ${grammar} grammar installed. Run /treesitter-lsp:install ${grammar}`, {
        timeoutMs: TOAST_MS,
      })
    }
  } catch {
    // The toast is a hint; the note still reaches the model.
  }
  return (
    `treesitter-lsp has no ${grammar} grammar installed, so its diagnostics and LSP results for ${path} are empty. ` +
    `The user can install it with /treesitter-lsp:install ${grammar}.`
  )
}
