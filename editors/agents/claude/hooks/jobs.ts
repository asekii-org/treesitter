// Grammar installs and updates that run in the background, each drawn as a progress row in the transcript.

import type { EngineInterface, On } from 'claude-code'

import { COMMAND, forgetInstalled, INSTALL_TIMEOUT_MS, run } from './grammars'

export type JobAction = 'install' | 'update'

export type Job = {
  id: string
  action: JobAction
  words: readonly string[]
  state: 'running' | 'done' | 'failed'
  output: string
}

const PREFIX = 'grammar-job-'
// The lines of a finished job's output its row shows.
const OUTPUT_LINES = 6

const jobs = new Map<string, Job>()
let counter = 0
const finished = new Set<() => void>()

// The grammars named by running jobs (`--all` for every grammar).
export function runningGrammars(): ReadonlySet<string> {
  const names = new Set<string>()
  for (const job of jobs.values()) {
    if (job.state === 'running') for (const word of job.words) if (!word.startsWith('-') || word === '--all') names.add(word)
  }
  return names
}

// Calls *listener* whenever a job finishes; returns the function that removes it.
export function onJobFinished(listener: () => void): () => void {
  finished.add(listener)
  return () => finished.delete(listener)
}

function describe(action: JobAction, words: readonly string[]): string {
  const names = words.filter(word => !word.startsWith('-'))
  const what = words.includes('--all') ? 'every grammar' : names.length > 0 ? names.join(', ') : 'installed grammars'
  return `${action === 'install' ? 'install' : 'update'} ${what}`
}

function outputOf(stdout: string, stderr: string): string {
  return [stdout.trimEnd(), stderr.trimEnd()].filter(part => part !== '').join('\n')
}

// Starts `treesitter-lsp grammar <action> <words>` with a progress row; undefined when the row cannot be placed, in
// which case nothing ran.
export async function startJob($: EngineInterface, action: JobAction, words: readonly string[]): Promise<Job | undefined> {
  counter += 1
  const job: Job = { id: `${PREFIX}${counter}`, action, words, state: 'running', output: '' }
  const placed = await $.ui.place({ id: job.id })
  if (!placed.isPlaced) return undefined
  jobs.set(job.id, job)

  void run($, ['grammar', action, ...words], INSTALL_TIMEOUT_MS).then(
    ({ exitCode, stdout, stderr }) => {
      job.state = exitCode === 0 ? 'done' : 'failed'
      job.output = outputOf(stdout, stderr)
    },
    error => {
      job.state = 'failed'
      job.output = `cannot run ${COMMAND}: ${error instanceof Error ? error.message : String(error)}`
    },
  ).finally(() => {
    forgetInstalled()
    for (const listener of finished) listener()
    $.ui.invalidate('ui.render')
  })
  return job
}

// Draws the progress row of each job this load started.
export function registerJobs(on: On): void {
  on('ui.render', { component: 'Placed' }, async ($, e, next) => {
    const job = e.props.plugin === $.plugin.name ? jobs.get(e.props.id) : undefined
    if (job === undefined) return next(e)

    const { Box, Text } = $.ui.resolve(e)
    const title = describe(job.action, job.words)
    if (job.state === 'running') {
      return Text({ dimColor: true, children: [`treesitter-lsp: ${title}…`] })
    }
    const lines = job.output === '' ? [] : job.output.split('\n')
    const shown = lines.slice(-OUTPUT_LINES)
    return Box({
      flexDirection: 'column',
      children: [
        Text({
          color: job.state === 'done' ? 'success' : 'error',
          children: [`treesitter-lsp: ${title} ${job.state === 'done' ? 'finished' : 'failed'}`],
        }),
        ...(lines.length > shown.length ? [Text({ dimColor: true, children: [`  … ${lines.length - shown.length} more lines`] })] : []),
        ...shown.map(line => Text({ dimColor: true, children: [`  ${line}`] })),
      ],
    })
  })
}
