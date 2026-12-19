// The grammars pane: the installed grammars, or every grammar of the release, with a button to install, update or
// reinstall each.

import type { EngineInterface, On } from 'claude-code'

import { type GrammarStatus, parseGrammars } from '../../shared/grammars.ts'
import { run } from './grammars'
import { onJobFinished, runningGrammars, startJob } from './jobs'

export const PANE = 'treesitter-grammars'

const STATUS_COLORS: Record<string, 'success' | 'warning' | 'error' | 'subtle'> = {
  installed: 'success',
  current: 'success',
  unmanaged: 'subtle',
  update: 'warning',
  available: 'subtle',
  broken: 'error',
  unavailable: 'subtle',
}

type View = {
  available: boolean
  filter: string
  loading: boolean
  grammars: readonly GrammarStatus[]
  note: string
}

const view: View = { available: false, filter: '', loading: false, grammars: [], note: '' }
let generation = 0
let unsubscribe: (() => void) | undefined

// Lists the grammars into the view; with *available* the release's, falling back to the installed ones offline.
async function load($: EngineInterface): Promise<void> {
  generation += 1
  const mine = generation
  view.loading = true
  $.ui.invalidate('ui.render')

  const list = async (available: boolean) => {
    const ran = await run($, ['grammar', 'list', '--json', ...(available ? ['--available'] : [])])
    if (ran.exitCode !== 0) throw new Error(ran.stderr.trim() || `exit ${ran.exitCode}`)
    return parseGrammars(ran.stdout) ?? []
  }
  let grammars: readonly GrammarStatus[] = []
  let note = ''
  try {
    grammars = await list(view.available)
  } catch (error) {
    const reason = error instanceof Error ? error.message : String(error)
    if (view.available) {
      try {
        grammars = await list(false)
        note = `release index unreachable (${reason}); showing installed grammars`
      } catch {
        note = `cannot list grammars: ${reason}`
      }
    } else {
      note = `cannot list grammars: ${reason}`
    }
  }
  if (mine !== generation) return
  Object.assign(view, { grammars, note, loading: false })
  $.ui.invalidate('ui.render')
}

// The install action a grammar's row offers, or undefined for none.
function actionOf(status: string): { label: string; action: 'install' | 'update'; force: boolean } | undefined {
  switch (status) {
    case 'available':
      return { label: 'Install', action: 'install', force: false }
    case 'update':
      return { label: 'Update', action: 'update', force: false }
    case 'broken':
      return { label: 'Reinstall', action: 'install', force: true }
    default:
      return undefined
  }
}

// Opens the grammars pane; false when Claude Code cannot show it here.
export async function openGrammars($: EngineInterface, available: boolean): Promise<boolean> {
  const opened = await $.ui.open({ id: PANE, title: 'Tree-sitter grammars', focus: true, closeOnEscape: true })
  if (!opened.isPlaced) return false
  view.available = available
  view.filter = ''
  unsubscribe?.()
  unsubscribe = onJobFinished(() => void load($))
  void load($)
  return true
}

// Starts a job from a button; a job that cannot show its row is not started, which a toast says.
function launch($: EngineInterface, action: 'install' | 'update', words: readonly string[]): void {
  void startJob($, action, words).then(job => {
    if (job === undefined) $.ui.toast(`Cannot show progress here; run /treesitter-lsp:${action} instead.`)
  })
  $.ui.invalidate('ui.render')
}

export function registerPane(on: On): void {
  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button, Input } = $.ui.resolve(e)
    const filter = view.filter.toLowerCase()
    const shown = view.grammars.filter(grammar => grammar.name.toLowerCase().includes(filter))
    const running = runningGrammars()
    const width = Math.max(8, ...shown.map(grammar => grammar.name.length)) + 2

    const rows = shown.map(grammar => {
      const action = actionOf(grammar.status)
      const busy = running.has(grammar.name) || running.has('--all')
      return Box({
        key: grammar.name,
        flexDirection: 'row',
        columnGap: 1,
        children: [
          Box({ width, children: [Text({ children: [grammar.name] })] }),
          Box({ width: 12, children: [Text({ color: STATUS_COLORS[grammar.status] ?? 'subtle', children: [grammar.status] })] }),
          busy
            ? Text({ dimColor: true, children: ['working…'] })
            : action === undefined
              ? Text({ dimColor: true, children: [grammar.installed?.slice(0, 7) ?? ''] })
              : Button({
                  key: `act-${grammar.name}`,
                  label: action.label,
                  onPress: () => launch($, action.action, [grammar.name, ...(action.force ? ['--force'] : [])]),
                }),
        ],
      })
    })

    // A failed listing is explained by the note alone.
    const failed = view.grammars.length === 0 && view.note !== ''
    const empty = view.loading
      ? 'Listing grammars…'
      : view.grammars.length === 0
        ? view.available
          ? 'The release lists no grammars.'
          : 'No grammars installed. Show the installable ones with "Show available".'
        : shown.length === 0
          ? `No grammar matches "${view.filter}".`
          : undefined

    return Box({
      flexDirection: 'column',
      gap: 1,
      children: [
        Input({
          key: 'filter',
          label: 'Filter',
          placeholder: 'grammar name',
          value: view.filter,
          autoFocus: true,
          onInput: value => {
            view.filter = value
            $.ui.invalidate('ui.render')
          },
          onSubmit: value => {
            view.filter = value
            $.ui.invalidate('ui.render')
          },
        }),
        Box({
          flexDirection: 'row',
          columnGap: 2,
          children: [
            Button({
              key: 'toggle',
              label: view.available ? 'Show installed' : 'Show available',
              onPress: () => {
                view.available = !view.available
                void load($)
              },
            }),
            Button({
              key: 'update-all',
              label: 'Update all',
              onPress: () => launch($, 'update', []),
            }),
            Button({ key: 'close', label: 'Close', role: 'dismiss', onPress: () => $.ui.close({ id: PANE }) }),
          ],
        }),
        ...(view.note === '' ? [] : [Text({ color: 'warning', children: [view.note] })]),
        ...(failed
          ? []
          : [
              empty === undefined
                ? Box({ flexDirection: 'column', children: rows })
                : Text({ dimColor: true, children: [empty] }),
            ]),
      ],
    })
  })
}
