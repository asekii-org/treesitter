// Claude mod for treesitter-lsp. The language server itself comes from .lsp.json; the mod adds what an LSP plugin
// cannot: a notice when the server or a file's grammar is missing (Claude Code logs both only under --debug), grammar
// commands answered without a model turn (a pane, and progress rows for installs), and LSP answers for files without
// an extension (lsp.ts).

import type { EngineInterface, Register } from 'claude-code'

import type { Settings } from '../../shared/client.ts'
import { registerBand } from './band'
import { COMMAND, type GrammarAction, grammarCommand, installedGrammars } from './grammars'
import { registerJobs, startJob } from './jobs'
import { answer, answersFor } from './lsp'
import { checkServer, grammarNotice, isServerMissing } from './notices'
import { openGrammars, registerPane } from './pane'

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

  registerBand(on)
  registerJobs(on)
  registerPane(on)

  // The pane and the progress rows where Claude Code can show them; the command's text otherwise.
  for (const [command, action] of Object.entries(ACTIONS)) {
    on('command.run', { command }, async ($, e) => {
      const words = e.args.split(/\s+/).filter(word => word !== '')
      if (action === 'list') {
        if (await openGrammars($, words.includes('--available'))) return { isTextDisplayOnly: true }
      } else if (action === 'update' || words.length > 0) {
        if ((await startJob($, action, words)) !== undefined) return { isTextDisplayOnly: true }
      }
      return grammarCommand($, action, e.args)
    }).catch(passOn)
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
