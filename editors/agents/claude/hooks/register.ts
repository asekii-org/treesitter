// Claude mod for treesitter-lsp. The language server itself comes from .lsp.json; the mod adds what an LSP plugin
// cannot: a notice when the server or a file's grammar is missing (Claude Code logs both only under --debug), grammar
// commands answered without a model turn, and LSP answers for files without an extension (lsp.ts).

import type { EngineInterface, Register } from 'claude-code'

import type { Settings } from '../../shared/client.ts'
import { COMMAND, type GrammarAction, grammarCommand, installedGrammars } from './grammars'
import { answer, answersFor } from './lsp'
import { checkServer, grammarNotice, isServerMissing } from './notices'

const ACTIONS: Record<string, GrammarAction> = {
  'treesitter-lsp:grammars': 'list',
  'treesitter-lsp:install': 'install',
  'treesitter-lsp:update': 'update',
}

// The plugin's options as .lsp.json passes them to Claude Code's own server.
function settingsOf(options: Readonly<Record<string, unknown>>): Settings {
  const directory = typeof options.query_directory === 'string' ? options.query_directory : ''
  const diagnostics = typeof options.diagnostics === 'string' ? options.diagnostics : ''
  return { command: COMMAND, queryDirectories: directory === '' ? [] : [directory], diagnostics }
}

// A failed hook leaves the event to Claude Code and the markdown commands, as without this mod.
function passOn<E, R>(_$: EngineInterface, e: E, next: { (e: E): R; called: boolean }): R {
  return next(e)
}

export const register: Register = (on, options) => {
  const settings = settingsOf(options)

  on('session.start', async ($, e, next) => {
    void checkServer($).then(() => installedGrammars($))

    return next(e)
  })

  for (const [command, action] of Object.entries(ACTIONS)) {
    on('command.run', { command }, ($, e) => grammarCommand($, action, e.args)).catch(passOn)
  }

  on('tool.call', { tool: 'LSP' }, async ($, e, next) => {
    if (isServerMissing()) return next(e)
    if (answersFor(e)) return { result: await answer($, e, settings) }

    const ran = await next(e)
    if (ran.deny !== undefined) return ran
    const note = await grammarNotice($, e.filePath)
    return note === undefined ? ran : { ...ran, context: [...(ran.context ?? []), note] }
  }).catch(passOn)

  on('tool.call', { tool: 'Edit' }, async ($, e, next) => {
    const ran = await next(e)
    if (ran.deny === undefined && ran.isError !== true) void grammarNotice($, e.file_path)
    return ran
  })

  on('tool.call', { tool: 'Write' }, async ($, e, next) => {
    const ran = await next(e)
    if (ran.deny === undefined && ran.isError !== true) void grammarNotice($, e.file_path)
    return ran
  })
}
